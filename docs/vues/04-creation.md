# La création d'un contenu

Code : `lib/application/screens/create/`.

Route : `/create`, ouverte par l'onglet Créer de l'accueil.

## Ce que voit l'utilisateur

1. Une barre du haut : la croix, et le bouton Publier, grisé tant que le contenu n'est pas publiable.
2. Quatre icônes pour choisir le type : texte, média, lien, dessin. Dès qu'il a saisi quelque chose pour un type, les
   autres se grisent.
3. Les champs communs : le flair (`f/…`), les tags, et la case « publier en anonyme ».
4. Les champs du type choisi.
5. Pendant la publication, une page de chargement recouvre le formulaire. En cas de succès, la page de création est
   remplacée par le détail du contenu publié.

## L'arbre de widgets

```mermaid
flowchart TD
    screen["CreateScreen (statique)"]
    screen --> form["CreateForm"]
    screen --> publishing["CreatePublishing (par-dessus)"]
    form --> close["AppCloseButton"]
    form --> publish["CreatePublishButton"]
    form --> selector["ContentTypeSelector"]
    form --> tags["TagSelectBox"]
    form --> text["TextContentForm"]
    form --> media["MediaContentForm"]
    form --> link["LinkContentForm"]
    form --> drawing["DrawingContentForm"]
    media --> upload["MediaUploadButton"]

    form -. watch .-> formNotifier["CreateFormNotifier"]
    publishing -. watch .-> publishingNotifier["CreatePublishingNotifier"]
    upload -. watch .-> uploadNotifier["MediaUploadButtonNotifier"]

    formNotifier --> getSettings["GetSettingsUsecase"]
    formNotifier --> removeImage["RemoveUploadedImageUsecase"]
    formNotifier -->|publish| publishingNotifier
    publishingNotifier --> saveContent["SaveContentUsecase"]
    publishingNotifier --> linkPreview["FetchLinkPreviewUsecase"]
    uploadNotifier --> getHosts["GetImageHostsUsecase"]
    uploadNotifier --> uploadImage["UploadImageUsecase"]
    uploadNotifier --> connect["ConnectImageHostUsecase"]
    uploadNotifier -->|addUploadedImage| formNotifier
    drawing -. read .-> draft["DrawingDraftNotifier (global)"]
```

`CreateScreen` est un simple `Stack` : le formulaire, et par-dessus `CreatePublishing`. Le formulaire reste intact
derrière la page de chargement, pour être retrouvé tel quel en cas d'échec.

## Un formulaire partagé par plusieurs widgets

C'est le cas d'école de la règle « quand plusieurs widgets partagent un formulaire, il vit dans le notifier » de
[../../CLAUDE.md](../../CLAUDE.md). Le sélecteur de type, les champs de chaque type, le champ des tags, le bouton
d'envoi de photo et le bouton Publier sont des widgets séparés. Plutôt que de se passer les contrôles de widget en
widget, chacun les lit dans `CreateFormNotifier` :

```dart
ReactiveTextField<String>(
  formControl: ref.read(createFormNotifierProvider.notifier).linkUrlControl,
  // …
)
```

`CreateFormNotifier` est un `AsyncNotifier<void>` `autoDispose`. Son état ne porte que le chargement des réglages
(la case « anonyme par défaut ») : les widgets réagissent aux contrôles eux-mêmes, avec
`ReactiveValueListenableBuilder`. `CreateForm` est le seul widget à l'observer : il le garde en vie tant que le
formulaire est affiché, et `ref.onDispose(form.dispose)` libère tous les contrôles d'un coup. `autoDispose` fait
repartir le formulaire de zéro à chaque ouverture, ce qui relit aussi le réglage « anonyme par défaut ».

### Les contrôles

| Groupe | Contrôle | Validators |
| ------ | -------- | ---------- |
| Commun | `typeControl` (`ContentType`, texte par défaut) | — |
| Commun | `flairControl` | `FlairValidator` |
| Commun | `tagsControl` (`List<Tag>`) | — |
| Commun | `isAnonymousControl` | — (initialisé par `GetSettingsUsecase`) |
| `textForm` | `textTitleControl`, `textBodyControl` | `NotEmptyValidator` |
| `mediaForm` | `mediaUrlsControl` (`List<String>`) | `NotEmptyValidator` |
| `mediaForm` | `mediaTitleControl` | `NotEmptyValidator` |
| `mediaForm` | `mediaBodyControl` | — |
| hors `mediaForm` | `mediaUrlInputControl` | `SafeUrlValidator` |
| `linkForm` | `linkTitleControl` | `NotEmptyValidator` |
| `linkForm` | `linkUrlControl` | `NotEmptyValidator`, `SafeUrlValidator` |
| `drawingForm` | `drawingControl` (`Drawing`) | `NotEmptyValidator` |
| `drawingForm` | `drawingTitleControl` | `NotEmptyValidator` |

`form` regroupe tout, pour écouter n'importe quel changement en un seul endroit et tout libérer d'un coup. Sa validité
n'a pas de sens : elle inclut les formulaires des types non choisis. La vraie règle est `isPublishable` :

```dart
bool get isPublishable {
  return flairControl.valid && activeForm.valid;
}
```

`mediaUrlInputControl` est volontairement **hors** de `mediaForm` : une adresse en cours de saisie ne doit pas bloquer
la publication.

### Les règles du formulaire

| Getter / méthode | Règle |
| ---------------- | ----- |
| `activeForm` | Le `FormGroup` du type choisi |
| `isTypeLocked` | Vrai dès qu'une valeur est saisie pour le type choisi : changer de type ferait perdre de vue la saisie |
| `addMediaUrl` | Vérifie l'adresse, l'ajoute sans doublon dans la limite de `maxMediaPerContent`, vide le champ ; une adresse refusée reste dans le champ avec son erreur |
| `addUploadedImage` | Ajoute une photo envoyée et retient son identifiant d'envoi ; une photo en trop est aussitôt retirée de chez l'hébergeur |
| `removeMediaUrl` | Retire un média ; si c'est une photo envoyée d'ici, la supprime chez l'hébergeur sans attendre |
| `publish` | Valide (en marquant tout comme touché pour afficher toutes les erreurs), construit le contenu, délègue à `CreatePublishingNotifier` |

`_uploadedImageIdsByUrl` ne retient que les photos envoyées **depuis ce formulaire**. Une adresse collée à la main
n'appartient pas à l'utilisateur : il n'y a rien à supprimer chez un hébergeur si elle est retirée.

Le contenu est construit avec `signatureId` = `anonymousSignatureId` si la case anonyme est cochée, sinon
`localSignatureId`. Son `sizeInBytes` vaut 0 : c'est `SaveContentUsecase` qui calcule le poids réel avant
l'enregistrement.

## La publication : `CreatePublishingNotifier`

`AsyncNotifier<void>` `autoDispose`, observé par `CreatePublishing` qui affiche la page de chargement tant que l'état
est en chargement.

Pourquoi un second notifier ? Publier un lien peut prendre quelques secondes, le temps de lire son aperçu sur le réseau.
Tout ce travail se fait ici, état en chargement du premier au dernier instant, sans toucher à l'état du formulaire.

| Méthode | Ce qu'elle fait |
| ------- | --------------- |
| `publish(content, uploadedImageIds)` | Texte, média ou dessin : `SaveContentUsecase`, en rattachant les photos envoyées au contenu |
| `publishLink(url, buildContent)` | Lit l'aperçu avec `FetchLinkPreviewUsecase` **si le domaine est dans la whitelist des liens**, sinon publie sans aperçu |

Lire l'aperçu, c'est contacter le site du lien sans que l'auteur ait rien ouvert : ce n'est fait que pour un domaine de
confiance. La décision est prise par le use case, avec la `linkPolicy` lue dans `TrustSettingsNotifier`.

Les deux retournent un `Either<String, Content>` : le message d'erreur, ou le contenu enregistré. En cas de succès, le
notifier invalide `homeFeedNotifierProvider` et `ownContentsSectionNotifierProvider`, où le contenu doit apparaître.

`CreatePublishButton` affiche ensuite une snackbar de succès et fait `context.pushReplacement(contentDetailPath, extra:
savedContent)` : le retour depuis le détail ramène à l'accueil, pas à un formulaire déjà publié.

## L'envoi de photos : `MediaUploadButtonNotifier`

Les médias ne transitent jamais entre téléphones : seules leurs adresses circulent. Pour publier une photo de sa
galerie, l'utilisateur l'envoie depuis **son propre compte** d'hébergeur.

`MediaUploadButton` a trois visages selon l'état :

| État | Affichage |
| ---- | --------- |
| Aucun hébergeur disponible dans ce build (`!isAnyHostAvailable`) | Rien : seules les adresses collées restent possibles |
| Pas de compte utilisable (`connectedKind == null`) | Un texte et un lien vers `/settings/image-hosts`, relu au retour |
| Compte utilisable | Un bouton, désactivé pendant l'envoi ou quand les médias sont au complet |

`upload()` met l'état en chargement pendant tout l'envoi (galerie, nettoyage des métadonnées, envoi), puis ajoute la
photo au formulaire avec `addUploadedImage`.

Si l'hébergeur refuse le jeton (`reconnectionRequired`), l'état porte `reconnectionKind`. Le widget l'écoute avec
`ref.listen` et propose de se reconnecter dans une popup (`TrustConfirmDialog`), sans quitter le formulaire. `reconnect`
appelle `ConnectImageHostUsecase`, puis relit les hébergeurs.

## Les champs par type

| Widget | Particularités |
| ------ | -------------- |
| `TextContentForm` | Le corps démarre sur une ligne et grandit avec le texte (`maxLines: null`) |
| `LinkContentForm` | Clavier URL pour l'adresse |
| `MediaContentForm` | Champ d'adresse avec bouton d'ajout, compteur `n / max`, vignette par média (affichée selon les listes de domaines de l'auteur), bouton de retrait |
| `DrawingContentForm` | Aperçu du dessin, bouton qui ouvre l'éditeur (voir ci-dessous) |

Tous les champs texte sont enveloppés dans `AppFieldFocusPulse`, qui fait pulser le halo du champ actif.

`TagSelectBox` n'affiche qu'un résumé des tags choisis. Un tap ouvre `/tag-picker`, qui renvoie la nouvelle sélection.
Voir [10-pages-de-choix.md](10-pages-de-choix.md).

## Le passage par l'éditeur de dessin

`DrawingContentForm._openEditor` choisit le dessin de départ dans cet ordre :

1. le **brouillon** en cours (`DrawingDraftNotifier`), s'il y en a un : c'est le travail le plus récent, interrompu
   avant d'être validé ;
2. sinon le dessin déjà dans le formulaire ;
3. sinon un dessin vide, à la surface choisie sur `/drawing-format`.

Puis il ouvre `/drawing-editor` et range le dessin validé dans `drawingControl`.

```dart
final start = draft ?? drawing ?? await context.push<Drawing>(drawingFormatPath);
// …
final edited = await context.push<Drawing>(drawingEditorPath, extra: start);
```

Le contrôle est lu **avant** toute navigation : si la page de création se fermait pendant l'édition, `ref` ne serait
plus utilisable. Voir [05-dessin.md](05-dessin.md).

## Pour aller plus loin

- `SaveContentUsecase`, `FetchLinkPreviewUsecase`, `UploadImageUsecase` : [../usecases/](../usecases/).
- Les hébergeurs d'images côté réglages : [09-parametres.md](09-parametres.md#hébergeurs-dimages).
