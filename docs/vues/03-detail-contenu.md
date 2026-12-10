# Le détail d'un contenu, et les visionneuses

Code : `lib/application/screens/content_detail/`, `lib/application/screens/media_viewer/`,
`lib/application/screens/drawing_viewer/`.

Routes : `/content-detail` (contenu en `extra`), `/media-viewer`, `/drawing-viewer`, `/reaction-picker`.

## Ce que voit l'utilisateur

De haut en bas :

1. Une barre avec la croix de fermeture, et la corbeille si le contenu est le sien.
2. Le flair (`f/france`), puis la signature de l'auteur (`s/pseudo` suivi de son bedbug animé). Un tap sur l'auteur
   ouvre sa page, sauf pour l'anonyme, commun à tous les auteurs anonymes.
3. Un trait, puis le titre en gras et l'âge du contenu en toutes lettres (« il y a 3 heures »).
4. Les statistiques (rebonds, réactions), suivies de tous les tags.
5. Le corps, selon le type : texte, lien avec son aperçu, carrousel de médias, ou dessin.
6. Les réactions, dispersées au hasard sur une surface plus claire, et un bouton « Réagir » (ou « Modifier ma
   réaction »).

## Quatre écrans, un squelette

Il y a un écran par type de contenu : `TextContentDetailScreen`, `LinkContentDetailScreen`, `MediaContentDetailScreen`,
`DrawingContentDetailScreen`. Le router choisit le bon avec `_contentDetailScreenFor` (voir
[01-navigation.md](01-navigation.md)).

Tous délèguent la mise en page à `ContentDetailSkeleton` et ne fournissent que leur `contentBody` :

| Écran | Corps |
| ----- | ----- |
| Texte | Le texte, en `AppTextStyles.contentPreview` |
| Lien | `AppLinkPreviewImage` (aperçu Open Graph), `AppExternalLink`, puis le texte optionnel |
| Média | `ContentMediaView`, puis la description optionnelle |
| Dessin | `AppDrawingImage` ; un tap ouvre `/drawing-viewer` |

Pourquoi un écran par type plutôt qu'un `switch` dans un seul ? Chaque écran reçoit son type concret, sans cast, et le
squelette reste ignorant des types.

Le squelette lui-même est statique : il ne fait que poser l'auteur, les statistiques, le corps et les réactions, qui
observent chacun leur état.

## L'arbre de widgets

```mermaid
flowchart TD
    skeleton["ContentDetailSkeleton (statique)"]
    skeleton --> close["AppCloseButton"]
    skeleton --> delete["DeleteContentButton (si isOwned)"]
    skeleton --> author["ContentDetailAuthor"]
    skeleton --> stats["ContentDetailStats"]
    skeleton --> body["contentBody"]
    skeleton --> reactions["ContentReactionsSection"]
    body --> mediaView["ContentMediaView (média)"]
    reactions --> sheet["ReactionComposerSheet (bottom sheet)"]

    delete -. watch .-> deleteNotifier["DeleteContentButtonNotifier"]
    author -. watch .-> authorNotifier["ContentAuthorNotifier(signatureId)"]
    stats -. watch .-> reactionsNotifier["ContentReactionsSectionNotifier(contentId)"]
    reactions -. watch .-> reactionsNotifier
    mediaView -. watch .-> trust["TrustSettingsNotifier"]
    sheet -. watch .-> composerNotifier["ReactionComposerSheetNotifier"]

    deleteNotifier --> deleteUc["DeleteOwnContentUsecase"]
    deleteNotifier --> purge["PurgeOrphanHostedImagesUsecase"]
    authorNotifier --> getSignature["GetSignatureUsecase"]
    reactionsNotifier --> getReactions["GetContentReactionsUsecase"]
    composerNotifier --> saveReaction["SaveReactionUsecase"]
    composerNotifier --> countReactions["CountContentReactionsUsecase"]
    composerNotifier -. publish .-> changes["ReactionCountChangesNotifier"]
```

`ContentDetailStats` et `ContentReactionsSection` observent le même notifier. Ce n'est pas une entorse : chacun
n'observe qu'**un** notifier, et le nombre de réactions découle des réactions déjà chargées pour l'affichage. Une
lecture à part (un `COUNT`) ferait double emploi.

## Les notifiers

### `ContentAuthorNotifier` (global)

`AsyncNotifierProvider.autoDispose.family`, un par identifiant de signature. Il appelle `GetSignatureUsecase`.

Un auteur illisible ne bloque pas la lecture : en cas d'échec, il retourne `anonymousSignature`. Le temps du chargement,
`ContentDetailAuthor` affiche aussi l'anonyme : la ligne garde sa place au lieu d'apparaître après coup.

Il est global parce que trois widgets l'observent : l'auteur du détail, l'en-tête de la page d'une signature et le
titre des résultats de recherche par signature.

### `ContentReactionsSectionNotifier`

`AsyncNotifierProvider.autoDispose.family`, un par contenu. Son état :

| Champ | Rôle |
| ----- | ---- |
| `reactions` | Réactions du contenu, dans un ordre aléatoire |
| `failureMessage` | Message si la lecture a échoué |
| `ownReaction` (getter) | Réaction de l'utilisateur (`authorId == localSignatureId`), `null` s'il n'a pas réagi |

Une signature n'a qu'une réaction par contenu : `ownReaction` permet au bouton de proposer de la modifier, et
préremplit le formulaire. Voir [../entites/](../entites/) pour les règles des réactions.

### `ReactionComposerSheetNotifier`

`AsyncNotifier<void>` : son état ne porte que le chargement, pour griser le bouton. `save(...)` retourne `null` ou le
message d'erreur.

Il est séparé de `ContentReactionsSectionNotifier` pour une raison précise : si l'enregistrement passait par le
notifier de la liste, la liste repasserait en chargement et la feuille ouverte au-dessus perdrait son contexte.

`save` construit la `Reaction` :

- signée par `localSignatureId`, **jamais en anonyme** : toutes les réactions anonymes partageraient le même auteur et
  se remplaceraient entre elles ;
- avec l'identifiant de la réaction remplacée s'il y en a une : les pairs ne reçoivent pas l'auteur, c'est
  l'identifiant qui leur permet de remplacer l'ancienne version ;
- en gardant sa date de création d'origine.

Après un succès :

1. `ref.invalidate(contentReactionsSectionNotifierProvider(contentId))` recharge la liste (et le nombre affiché) ;
2. `CountContentReactionsUsecase` relit le nombre réel, puisque le plafond de réactions a pu en écarter une ;
3. le nombre est publié dans `ReactionCountChangesNotifier`, pour le fil et les résultats de recherche restés dessous.

### `DeleteContentButtonNotifier` (widget partagé)

Voir [12-widgets-partages.md](12-widgets-partages.md#boutons). Sur la page de détail, `onDeleted` ferme la page.

## Le formulaire de réaction

`ReactionComposerSheet` est une bottom sheet ouverte par `ReactionComposerSheet.show(...)`. Le formulaire vit dans son
`State`, comme le veut la règle par défaut de [../../CLAUDE.md](../../CLAUDE.md) :

| Contrôle | Type | Validators | Valeur par défaut |
| -------- | ---- | ---------- | ----------------- |
| `_avatarFramesControl` | `List<String>` | `NotEmptyValidator` | Réaction actuelle, sinon bedbug de la signature |
| `_bubbleTextControl` | `String` | `NotEmptyValidator`, `ReactionBubbleValidator` | Réaction actuelle |
| `_bubbleFontControl` | `TextFont` | — | Réaction actuelle, sinon `TextFont.standard` |
| `_colorControl` | `Color` | — | Réaction, sinon signature, sinon `AppColors.primary` |
| `_ghostSpeedControl` | `double` | — | Réaction, sinon signature |
| `_avatarFrameSpeedControl` | `double` | — | Réaction, sinon signature |

Interactions notables :

- **Aperçu en direct** : un `StreamBuilder` sur `_form.valueChanges` redessine l'`AppReactionBubble` à chaque
  changement. L'utilisateur voit exactement ce qui sera affiché.
- **Changer de bedbug** ouvre `/reaction-picker` (le catalogue de `AvatarPickerScreen`, avec un autre titre) et
  attend les frames au retour.
- Le curseur de vitesse d'animation n'apparaît que pour un bedbug d'au moins deux frames
  (`ReactiveValueListenableBuilder` sur `_avatarFramesControl`) : il serait sans effet sur un bedbug fixe.
- La feuille remonte au-dessus du clavier (`MediaQuery.viewInsetsOf(context).bottom`).
- Le bouton `AppFormSubmitButton` reste grisé tant que le formulaire est invalide. En cas d'échec, la feuille reste
  ouverte avec une snackbar.

## Les réactions affichées

`ContentReactionsSection` place les réactions avec `AppScatter` : au hasard sur toute la largeur, sans chevauchement,
12 px d'écart au moins (plus que le tremblement de l'effet ghost). La graine est `contentId.hashCode` : les réactions
gardent leur place tant que la page reste ouverte, au lieu de sauter à chaque reconstruction.

Chaque réaction est enveloppée dans `AppScrollReveal` : elle apparaît avec un rebond quand elle entre entièrement à
l'écran, et s'efface dès qu'elle commence à en sortir. Une bulle sur deux est pincée à droite (`isMirrored`) pour varier
les formes. Voir [12-widgets-partages.md](12-widgets-partages.md).

## Les médias d'un contenu

`ContentMediaView` montre les médias en entier, sans recadrage, dans un `PageView` d'une hauteur fixe (la moitié de
l'écran) : les proportions d'un média distant ne sont connues qu'une fois chargé, et une hauteur fixe évite que la page
saute. Un badge `1/3` indique la position quand il y en a plusieurs.

Un tap ouvre la visionneuse, sauf pour une vidéo dont le domaine n'est pas en greylist : elle se lit sur place. Une
vidéo en greylist n'est qu'une vignette floutée, et se lit dans la visionneuse.

## La visionneuse de médias

`MediaViewerScreen` (`/media-viewer`, `extra: MediaViewerParams(media, initialIndex)`) :

- fait défiler les médias horizontalement, en partant de celui touché ;
- rend les images zoomables (`InteractiveViewer`, zoom ×4 au plus) ; pas les vidéos, dont le zoom intercepterait les
  gestes du lecteur ;
- affiche les médias de la greylist **sans flou** (`isGreyRevealed: true`) : l'ouvrir en grand est le geste volontaire
  qui les dévoile. Un domaine inconnu reste voilé tant qu'il n'a pas été confirmé.

Le seul état observé est celui du bouton d'enregistrement, `MediaViewerDownloadButton`, avec son
`MediaViewerDownloadButtonNotifier` :

1. `FetchMediaUsecase` télécharge le média avec les **mêmes règles** que l'affichage : la politique des médias, et
   `isConfirmed` lu dans `RevealedUrlsNotifier` pour un domaine inconnu ; la taille est bornée par
   `maxGalleryMediaBytes`.
2. `SaveMediaToGalleryUsecase` l'enregistre dans la galerie.

Le bouton reçoit `currentMediaUrl` sous forme de **fonction**, lue au moment du tap : l'utilisateur fait défiler les
médias sans que le bouton se reconstruise.

## La visionneuse de dessin

`DrawingViewerScreen` (`/drawing-viewer`, `extra: DrawingViewerParams(drawing, cacheKey)`) affiche le dessin en grand,
zoomable ×4. La `cacheKey` est la même que sur la page d'origine (l'identifiant du contenu) : l'image déjà calculée est
réutilisée au lieu d'être recalculée. Voir [05-dessin.md](05-dessin.md).

## Pour aller plus loin

- Les règles des réactions (plafonds, une par signature) : [../entites/](../entites/) et [../usecases/](../usecases/).
- La confiance des médias et des liens : [12-widgets-partages.md](12-widgets-partages.md#médias-distants).
