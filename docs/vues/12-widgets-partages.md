# Les widgets partagés

Code : `lib/application/widgets/`.

Avant de créer un widget, cherche ici. Un widget va dans `widgets/` quand il sert à plusieurs écrans ; il est rangé par
famille, à côté des helpers techniques que seule sa famille utilise (`widgets/media/trusted_media_loader.dart`). Il suit
les mêmes règles qu'un widget d'écran : il observe au plus un notifier, et ce notifier vit à côté de lui.

## Boutons

`widgets/buttons/`

| Widget | À quoi il sert |
| ------ | -------------- |
| `AppCloseButton` | Croix de fermeture en haut à gauche d'une vue plein écran ; `Navigator.pop` par défaut |
| `AppGradientButton` | Bouton principal (Publier, Commencer) ; grisé sans `onTap`, loader avec `isLoading` |
| `AppFormSubmitButton` | Bouton d'envoi désactivé tant que le `FormGroup` passé n'est pas valide : le formulaire montre d'emblée qu'il est incomplet |
| `DeleteContentButton` | Corbeille d'un contenu de l'utilisateur, avec confirmation |
| `AppLoadingButton` | Bouton avec état de chargement (non utilisé aujourd'hui) |

`DeleteContentButton` observe `DeleteContentButtonNotifier` pour se désactiver pendant la suppression : deux taps
rapprochés ne lancent pas deux suppressions. Il ouvre d'abord `DeleteContentDialog`, qui rappelle que la suppression est
**locale** : les copies déjà transmises à d'autres téléphones ne disparaîtront pas.

`DeleteContentButtonNotifier.delete` appelle `DeleteOwnContentUsecase`. En cas de succès, il invalide « Mes posts » et
le fil, puis lance `PurgeOrphanHostedImagesUsecase` sans attendre (les photos du post sont supprimées chez
l'hébergeur ; sans réseau, la purge du prochain démarrage s'en charge). Il retourne `null` ou le message : sur la page
de détail, l'appelant ferme la page ; dans « Mes posts », il reste sur la liste.

## Listes et tuiles de contenus

`widgets/content_list/`, `widgets/content_tile/`

| Widget | À quoi il sert |
| ------ | -------------- |
| `ContentListView` | Liste de contenus : filtrage par confiance, pagination, rafraîchissement, ouverture du détail |
| `ContentViewTracker` | Prévient quand un élément est resté 1 s à l'écran (au moins à moitié) |
| `ContentWidget` | Tuile commune : bedbug de l'auteur, flair, âge, puis le corps et les statistiques |
| `TextContentWidget`, `LinkContentWidget`, `MediaContentWidget`, `DrawingContentWidget` | Corps compact de chaque type |

`ContentListView` est détaillée dans [02-accueil.md](02-accueil.md#contentlistview--la-liste-partagée). Une tuile ne
fait aucune lecture : l'auteur et le nombre de réactions viennent du `ContentDetailed` lu par la liste. La tuile média a
une hauteur fixe (30 % de l'écran) pour que le fil ne saute pas au chargement des images ; une vidéo n'y est qu'une
vignette.

## Médias distants

`widgets/media/`

Un média n'est jamais copié entre téléphones : seule son adresse circule. L'afficher, c'est contacter un site choisi par
un inconnu. Tout passe donc par la politique de confiance de l'utilisateur, à un seul endroit.

| Widget / classe | À quoi il sert |
| --------------- | -------------- |
| `AppRemoteMedia` | **Seul point d'entrée** pour afficher un média distant : décide selon la confiance du domaine |
| `AppUnknownRemoteMedia` | Domaine inconnu : voile tant que le média n'a pas été dévoilé |
| `AppMediaVeil` | Le voile : montre le domaine, demande confirmation (`TrustConfirmDialog`), puis dévoile pour la session |
| `AppRemoteImage` | Image ou gif, décodé à la largeur de l'écran au plus |
| `AppRemoteVideo` | Vidéo lue à la demande, avec `AppRemoteVideoNotifier` |
| `AppMediaPlaceholder` | Fond neutre de même taille pendant un chargement, une erreur ou un masquage |
| `TrustedMediaLoader` | Télécharge les octets d'une image via `FetchMediaUsecase` |
| `TrustedNetworkImage` | `ImageProvider` qui délègue au `TrustedMediaLoader`, avec le cache d'images de Flutter |

```mermaid
flowchart TD
    remote["AppRemoteMedia (watch TrustSettingsNotifier)"]
    remote -->|invalide| broken["AppMediaPlaceholder (cassé)"]
    remote -->|inconnu| unknown["AppUnknownRemoteMedia (watch RevealedUrlsNotifier)"]
    unknown -->|pas dévoilé| veil["AppMediaVeil"]
    unknown -->|dévoilé| media
    remote -->|greylist, non dévoilé| blurred["flou + icône"]
    remote -->|whitelist ou greylist dévoilée| media["AppRemoteImage / AppRemoteVideo"]
    media --> loader["TrustedNetworkImage → TrustedMediaLoader → FetchMediaUsecase"]
```

Pourquoi `TrustedNetworkImage` plutôt que `NetworkImage` ? `NetworkImage` suit les redirections sans rien vérifier : un
domaine de confiance pourrait faire charger une image depuis n'importe quel site. Le loader vérifie chaque redirection.
Même raison pour les vidéos : le lecteur suit les redirections tout seul, donc `AppRemoteVideoNotifier` cherche d'abord
l'adresse finale, chaque redirection vérifiée, avant de la confier au lecteur. Rien n'est chargé tant que l'utilisateur
n'a pas lancé la lecture, et le lecteur est libéré dès que plus rien n'affiche la vidéo.

Les règles de confiance elles-mêmes (`UrlTrustPolicy.evaluate`) sont dans [../entites/](../entites/).

## Liens

`widgets/links/`

| Widget | À quoi il sert |
| ------ | -------------- |
| `AppExternalLink` | Lien en toutes lettres : whitelist ouverte directement, greylist ou inconnu sur confirmation, adresse piégée jamais ouverte (affichée en texte) |
| `AppLinkPreviewImage` | Image Open Graph : ne prend aucune place si son domaine n'est pas accepté, floutée en greylist |

## Dialogues

`widgets/dialogs/`

| Widget | À quoi il sert |
| ------ | -------------- |
| `DeleteContentDialog` | Confirmation de suppression, avec le rappel que la suppression est locale |
| `TrustConfirmDialog` | Confirmation générique (média ou lien d'un domaine non sûr, reconnexion, déconnexion) ; se ferme avec `true` ou `false` |

Chaque dialogue s'ouvre par sa méthode statique `show(context, …)`.

## Dessin

`widgets/drawing/`

| Widget / provider | À quoi il sert |
| ----------------- | -------------- |
| `AppDrawingImage` | Dessin à ses proportions, sans lissage |
| `drawingImageProvider` | Image d'un dessin, calculée une fois par clé et gardée tant qu'elle est affichée |

Voir [05-dessin.md](05-dessin.md#afficher-un-dessin-hors-de-léditeur).

## Champs de formulaire

`widgets/fields/`

| Widget | À quoi il sert |
| ------ | -------------- |
| `AppFieldFocusPulse` | À poser autour de **tout** champ : le halo du champ actif grossit et rétrécit lentement |
| `AppPulseInputBorder` | La bordure qui dessine ce halo, interrompue devant le label flottant |
| `AppSelectBox<T>` | Champ de sélection qui ouvre `/select-options` (voir [10-pages-de-choix.md](10-pages-de-choix.md)) |
| `AppSelectOption<T>` | Une option : valeur, libellé, style |
| `ContentSearchInput` | Champ de recherche arrondi, clair ou sombre, éditable ou leurre en lecture seule |
| `ReactiveAppDecimalFormField`, `ReactiveAppNameFormField` | Champs décimal et nom propre (non utilisés aujourd'hui, et liés par `formControlName`) |

Le halo est dessiné par la bordure plutôt que par un widget autour du champ : seule la bordure connaît le rectangle
exact de la zone de saisie, sans le message d'erreur ni le compteur.

## Effet ghost

`widgets/ghost/`

L'effet ghost est la signature visuelle de BedBug : deux couches qui tremblent de façon désynchronisée, celle du dessous
teintée d'une couleur.

| Widget | À quoi il sert |
| ------ | -------------- |
| `AppGhostAnimation` | Le moteur : produit à chaque frame les décalages des couches, sans rien dessiner |
| `AppGhostEffect` | Composition par défaut : la silhouette teintée dessous, le widget tel quel dessus |
| `AppGhostText` | Raccourci pour un texte |
| `AppGhostIcon` | Icône dont les deux couches pulsent (échelle) |

`AppGhostAnimation` est pensé pour les longues listes : ses contrôleurs ont des durées premières entre elles (le
mouvement ne se répète jamais à l'identique), chaque animation est redessinée seule, et elle se met **en pause** dès
qu'elle sort de la zone visible de son défilement (avec une marge de 50 px pour ne jamais la voir démarrer).

## En-têtes, séparateurs, navigation

| Widget | Dossier | À quoi il sert |
| ------ | ------- | -------------- |
| `AppPageHeader` | `headers/` | En-tête standard : retour optionnel, titre, préfixe optionnel (`f/`, `s/`) |
| `AppListSeparator` | `separators/` | Séparateur de liste en retrait des bords |
| `AppNavBar`, `AppNavBarItem` | `navbar/` | Barre de navigation : items de même largeur, item sélectionné en `primary`, item animé qui « fantôme » |

`appNavBarBaseHeight` (60) est dans `app_nav_bar.config.dart` : l'accueil s'en sert pour la hauteur de sa barre
escamotable.

## Icônes dessinées

`widgets/icons/`

| Widget | À quoi il sert |
| ------ | -------------- |
| `AppIcon` | **Seule** façon d'afficher une icône : un SVG de `AppIcons`, qui suit le thème d'icônes comme un `Icon` |
| `AppBounceIcon` | Icône de rebond (balle qui rebondit), dessinée au `CustomPainter` |
| `AppBurstIcon` | Icône de réaction (explosion de BD), dessinée au `CustomPainter` |

Voir [13-design-system.md](13-design-system.md#icônes) pour ajouter une icône.

## Réactions et dispersion

| Widget | Dossier | À quoi il sert |
| ------ | ------- | -------------- |
| `AppReactionBubble` | `reactions/` | Une réaction : bedbug et bulle, animés ensemble d'un effet ghost |
| `ReactionBubbleLayer` | `reactions/` | Un calque d'une réaction, même mise en page pour que les calques se superposent au pixel |
| `AppScatter` | `scatter/` | Disperse ses enfants au hasard sur la largeur, sans chevauchement, à partir d'une graine |
| `RenderScatter`, `placeScattered` | `scatter/` | La boîte de rendu et l'algorithme de placement |

`AppReactionBubble` sert à la fois à la liste des réactions et à l'aperçu du formulaire : l'utilisateur voit exactement
ce qui sera affiché. Son style de rendu est une seule constante, `appReactionBubbleStyle`.

`AppScatter` est un `MultiChildRenderObjectWidget` : il faut mesurer chaque enfant à sa taille naturelle (un long
message prend plus de place qu'un bedbug seul) avant de placer. Le placement tire des positions au hasard dans une zone
1,6 fois plus grande que la surface cumulée, l'agrandit de 10 % après 30 tirages ratés, et pose un élément sous tous les
autres après 300 tirages : il se termine toujours.

## Défilement

`widgets/scroll/`

| Widget | À quoi il sert |
| ------ | -------------- |
| `AppScrollReveal` | Fait apparaître un élément avec un rebond quand il entre entièrement à l'écran, et l'efface dès qu'il commence à sortir ; sa place ne change jamais |
| `AppStickyTop` | Garde un enfant en haut de la zone de défilement tant que son parent est visible, à n'importe quelle profondeur (l'aperçu du formulaire de signature) |
| `ScrollVisibility` | Position d'un widget par rapport à la zone visible de son défilement |

`AppStickyTop` calcule son décalage **au dessin**, pas au build : un défilement ne reconstruit ni l'aperçu ni le
formulaire qui l'entoure.

## Signature

`widgets/signature/`

| Widget | À quoi il sert |
| ------ | -------------- |
| `AppSignatureForm` (+ notifier) | Formulaire de profil, partagé par la création de signature et les paramètres |
| `AppSignatureAvatar` | Bedbug d'une signature, animé, avec son effet ghost |
| `AppBedbugFrames` | Bedbug frame après frame (400 ms par frame à vitesse normale), à la largeur de sa frame la plus large |
| `AppSignatureBio` | Description d'une signature, centrée, dans sa police |
| `AppGhostColorSelector` | Couleurs prédéfinies en un tap, et une pastille qui ouvre un color picker libre |
| `AppGhostSpeedSlider`, `AppAvatarFrameSpeedSlider` | Curseurs d'intensité et de vitesse, aux bornes du domaine |
| `SocialLinksEditor`, `SocialHandleDialog` | Liens vers les réseaux, ajoutés en deux étapes |
| `LinkedinClickChallengeDialog` (+ notifier), `ClownBedbugDialog` | La confirmation à 100 clics pour LinkedIn |

`AppBedbugFrames` prend la taille de sa frame la plus large : sans cela, un bedbug dont une frame est plus longue (un
bras qui se tend) ferait sauter tout ce qui l'entoure. Détails dans [08-signature.md](08-signature.md).

## Snackbars

`widgets/snackbars/`

`AppSnackbar.showError(context, message)` et `AppSnackbar.showSuccess(context, message)` sont les deux seules façons
d'afficher un message ponctuel. Fond sombre, texte blanc, une rangée de bedbugs discrets qui tremblent
(`SnackbarBedbugBackground`), et une bordure qui pulse (`SnackbarPulseBorder`). Le succès est lent et discret ; l'erreur
est frénétique, impossible à rater.

## Statistiques, tags, textes

| Widget | Dossier | À quoi il sert |
| ------ | ------- | -------------- |
| `AppStat` | `stats/` | Icône + nombre, avec un léger effet ghost dont la couleur distingue les statistiques |
| `ContentStats` | `stats/` | Rebonds puis réactions d'un contenu ; le nombre de réactions n'apparaît qu'une fois connu |
| `AppTag` | `tags/` | Étiquette colorée ; avec plusieurs couleurs, texte, fond et bordure suivent le même dégradé |
| `AppPrefixedText` | `texts/` | Nom précédé de `f/` ou `s/`, préfixe en gras avec un léger effet ghost |
| `AppLoadingText` | `texts/` | Texte dont les lettres apparaissent une à une, en boucle |
| `AppTextFontSelector` | `texts/` | Choix d'une police, chaque nom écrit dans sa police |
| `AppText` | `texts/` | Message d'erreur ou d'info animé (non utilisé aujourd'hui) |
| `AppImageCountBadge` | `images/` | Pastille `1/3` sur une image d'une série |

`ContentStats` reçoit le nombre de réactions de l'appelant (la liste ou les réactions du détail) : aucune lecture par
tuile.

## Widgets non utilisés

Au moment de l'écriture, ces widgets ne sont utilisés nulle part : `AppLoadingButton`, `AppText`,
`ReactiveAppDecimalFormField`, `ReactiveAppNameFormField`. Les deux derniers sont des `StatelessWidget` liés par
`formControlName`, ce que [../../CLAUDE.md](../../CLAUDE.md) interdit désormais. Les validators qui vont avec
(`DecimalValidator`, `NotNegativeValidator`, `NoDigitsValidator`, `EmailFormatValidator`, `PasswordValidator`) sont dans
le même cas.
