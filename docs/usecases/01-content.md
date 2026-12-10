# Scope `content` : publier, charger, supprimer

Ce scope couvre la vie d'un contenu sur le téléphone de son auteur (publication, brouillon de dessin, suppression) et
le chargement des médias distants. Les règles d'un contenu (`Drawing.isValid`, `Content.sizeInBytesOf`) sont décrites
dans [`../entites/`](../entites/).

Dossier : [`lib/logic/usecases/content/`](../../lib/logic/usecases/content/).

| Use case | En une ligne | Appelé par |
| -------------------------- | ------------------------------------------------------------ | ------------------------------------------ |
| `SaveContentUsecase` | Publier un contenu, avec son poids recalculé | `CreatePublishingNotifier` |
| `FetchLinkPreviewUsecase` | Lire l'aperçu d'un lien, seulement s'il est de confiance | `CreatePublishingNotifier` |
| `FetchMediaUsecase` | Télécharger un média en vérifiant chaque redirection | `TrustedMediaLoader`, `AppRemoteVideoNotifier`, `MediaViewerDownloadButtonNotifier` |
| `SaveMediaToGalleryUsecase` | Garder un média dans la galerie du téléphone | `MediaViewerDownloadButtonNotifier` |
| `GetDrawingDraftUsecase` | Reprendre un dessin interrompu | `DrawingDraftNotifier` |
| `SaveDrawingDraftUsecase` | Enregistrer ou effacer le dessin en cours | `DrawingDraftNotifier` |
| `GetOwnContentsUsecase` | Lister tout ce que l'utilisateur a publié | `OwnContentsSectionNotifier` |
| `DeleteOwnContentUsecase` | Retirer un post regretté | `DeleteContentButtonNotifier` |
| `ClearContentsUsecase` | Vider le téléphone de tous ses contenus | aucun appelant dans l'application |

## Publier un contenu

```mermaid
sequenceDiagram
  participant Form as CreateFormNotifier
  participant Pub as CreatePublishingNotifier
  participant Link as FetchLinkPreviewUsecase
  participant Save as SaveContentUsecase
  participant Up as UploadedImageRepository
  participant C as ContentRepository

  alt contenu lien
    Pub->>Link: rawUrl + linkPolicy
    Link-->>Pub: OgMetadata, ou échec
    Note over Pub: échec = lien publié sans aperçu
  end
  Form->>Pub: publish(content, uploadedImageIds)
  Pub->>Save: SaveContentParams
  Save->>Save: dessin hors limites ? invalidContent
  Save->>Save: sizeInBytes = Content.sizeInBytesOf(content)
  Save->>Up: attachToContent(uploadedImageIds, content.id)
  Save->>C: addOne(content)
  Save-->>Pub: Right(content)
  Pub->>Pub: invalide le fil et la liste « mes contenus »
```

### `SaveContentUsecase`

[`save_content.usecase.dart`](../../lib/logic/usecases/content/save_content/save_content.usecase.dart)

**Besoin.** Persister un contenu que l'utilisateur vient d'écrire. Le formulaire envoie un poids provisoire
(`sizeInBytes`) : il n'est pas fiable, et pourtant le budget des échanges et le choix des contenus à supprimer quand le
stockage est plein reposent dessus. Le use case le recalcule donc toujours avec `Content.sizeInBytesOf`.

| | |
| ------------ | ---------------------------------------------------------------------------------- |
| Params | `content` (l'entité complète), `uploadedImageIds` (envois de photos, vide par défaut) |
| Résultat | Le `Content` enregistré |
| Dépendances | `ContentRepository`, `UploadedImageRepository`, `ErrorLogRepository` |

| Échec | Quand |
| --------------- | ---------------------------------------------------------------- |
| `invalidContent` | Un `DrawingContent` dont `Drawing.isValid` refuse le dessin |
| `storageError` | `DatasourceException` |
| `unknown` | Tout le reste (y compris une `DataException`) |

**Règle notable : l'ordre des écritures.** Les photos sont rattachées au contenu **avant** qu'il soit enregistré.
Si l'enregistrement échoue ensuite, les photos pointent vers un contenu absent : elles sont orphelines et la purge les
supprimera. Dans l'ordre inverse, un rattachement raté laisserait un post publié dont les photos seraient supprimées
comme abandonnées. Voir [09-image-host.md](09-image-host.md).

**Appelant.** `CreatePublishingNotifier.publish` et `publishLink`. En cas de succès, il invalide
`homeFeedNotifierProvider` et `ownContentsSectionNotifierProvider`.

### `FetchLinkPreviewUsecase`

[`fetch_link_preview.usecase.dart`](../../lib/logic/usecases/content/fetch_link_preview/fetch_link_preview.usecase.dart)

**Besoin.** Un lien avec son image et son titre se comprend d'un coup d'œil. Mais lire l'aperçu, c'est contacter le
site sans que l'auteur ait rien ouvert : le site voit l'adresse IP du téléphone. Le use case ne le fait donc que si
l'URL passe `SafeUrl.parse` **et** si son domaine est en whitelist de liens (`UrlTrust.trusted`, la greylist ne suffit
pas).

| | |
| ------------ | -------------------------------------------------------------- |
| Params | `rawUrl` (saisie brute), `policy` (la `linkPolicy` de l'utilisateur) |
| Résultat | `OgMetadata` |
| Dépendances | `OgMetadataGateway` |

| Échec | Quand |
| ---------------- | -------------------------------------------------------- |
| `invalidUrl` | `SafeUrl.parse` refuse l'adresse |
| `untrustedDomain` | Le domaine n'est pas en whitelist de liens |
| `unavailable` | `OgMetadataException` (réseau, délai, réponse vide) |
| `unknown` | Erreur imprévue |

**Appelant.** `CreatePublishingNotifier.publishLink`. **Un échec n'empêche jamais de publier** : le notifier remplace
l'aperçu par un `OgMetadata()` vide et publie quand même.

## Charger un média distant

### `FetchMediaUsecase`

[`fetch_media.usecase.dart`](../../lib/logic/usecases/content/fetch_media/fetch_media.usecase.dart)

**Besoin.** Les listes de domaines ne protègent rien si elles ne s'appliquent qu'à la première requête : un domaine de
confiance peut rediriger n'importe où, et un client HTTP qui suit les redirections tout seul contournerait les listes.
Ce use case suit donc lui-même chaque redirection, et revérifie chaque nouvelle adresse. C'est **le seul** point
d'entrée pour charger un média.

```mermaid
flowchart TD
  start([rawUrl]) --> parse{SafeUrl.parse}
  parse -- refusée --> invalid[invalidUrl]
  parse -- ok --> allowed{domaine accepté ?}
  allowed -- non --> untrusted[untrustedDomain]
  allowed -- oui --> get[MediaHttpGateway.get]
  get -- corps --> ok([Right FetchedMedia])
  get -- erreur --> err[notFound / tooLarge / unavailable]
  get -- redirection --> resolve[résoudre Location, repasser SafeUrl.parse]
  resolve -- refusée --> invalid
  resolve -- "plus de 5 redirections" --> many[tooManyRedirects]
  resolve -- ok --> allowed
```

**Qu'est-ce qu'un domaine accepté ?** Selon `UrlTrustPolicy.evaluate` sur la `mediaPolicy` :

| Niveau | Accepté ? |
| ---------- | ------------------------------------------------------------------------------------------ |
| `trusted` | Oui |
| `grey` | Oui : c'est à l'écran de flouter le média et de demander confirmation avant d'appeler |
| `unknown` | Seulement si `isConfirmed`, **et** seulement sur le domaine d'origine : une redirection vers un autre domaine inconnu reste refusée |
| `invalid` | Jamais |

| | |
| ------------ | ------------------------------------------------------------------------------------------------- |
| Params | `rawUrl`, `policy`, `isConfirmed` (défaut `false`), `isBodyNeeded` (défaut `true`), `maxBytes` (défaut `maxImageBytes`, 15 Mo) |
| Résultat | `FetchedMedia(url, bytes)` : l'adresse finale après redirections, et les octets (vides si `isBodyNeeded` est faux) |
| Dépendances | `MediaHttpGateway` |
| Config | `maxMediaRedirects = 5`, `maxImageBytes = 15 Mo` |

| Échec | Quand |
| ------------------ | ------------------------------------------------------------ |
| `invalidUrl` | Adresse d'origine ou de redirection refusée par `SafeUrl.parse` |
| `untrustedDomain` | Domaine refusé, à n'importe quel saut |
| `tooManyRedirects` | Plus de `maxMediaRedirects` redirections |
| `notFound`, `tooLarge` | Réponse du gateway |
| `unavailable` | Réseau, serveur, ou erreur imprévue (journalisée) |

**Appelants.**

- `TrustedMediaLoader` (images et gifs du fil) : charge les octets avec la `mediaPolicy` du moment.
- `AppRemoteVideoNotifier` : `isBodyNeeded: false`. Il ne veut que l'adresse finale vérifiée, qu'il passe ensuite au
  lecteur vidéo.
- `MediaViewerDownloadButtonNotifier` : `maxBytes: maxGalleryMediaBytes` (50 Mo) pour laisser passer une courte vidéo,
  puis `SaveMediaToGalleryUsecase`.

Dans les trois cas, `isConfirmed` vient de `revealedUrlsNotifierProvider` : vrai si l'utilisateur a déjà tapé sur ce
média flouté.

### `SaveMediaToGalleryUsecase`

[`save_media_to_gallery.usecase.dart`](../../lib/logic/usecases/content/save_media_to_gallery/save_media_to_gallery.usecase.dart)

**Besoin.** Les médias ne vivent pas dans l'app mais chez leur hébergeur, qui peut les retirer à tout moment.
L'utilisateur doit pouvoir garder ceux qui lui plaisent. Mais la galerie ne doit jamais recevoir une page web ou un
exécutable déguisé : le format est vérifié **sur les octets** (`MediaFileFormat.detect`), jamais sur l'extension.

| | |
| ------------ | ------------------------------------------------------ |
| Params | `bytes` (téléchargés par `FetchMediaUsecase`) |
| Résultat | `void` |
| Dépendances | `MediaGalleryGateway` |
| Config | `maxGalleryMediaBytes = 50 Mo` (utilisé par l'appelant) |

| Échec | Quand |
| ------------------ | ---------------------------------------------------- |
| `unsupportedFormat` | Les octets ne sont ni une image ni une vidéo connues |
| `accessDenied` | `MediaGalleryException` avec `isAccessDenied` |
| `saveError` | Autre erreur de la galerie, ou erreur imprévue |

## Le brouillon de dessin

Dessiner prend du temps, et le téléphone interrompt : un appel, une autre app, et le système peut fermer BedBug.
Le dessin en cours est donc enregistré à chaque trait et repris à la prochaine ouverture de l'éditeur. Les deux use
cases sont appelés par `DrawingDraftNotifier`.

### `GetDrawingDraftUsecase`

[`get_drawing_draft.usecase.dart`](../../lib/logic/usecases/content/get_drawing_draft/get_drawing_draft.usecase.dart)

| | |
| ------------ | ------------------------------------------------------------ |
| Params | `NoParams` |
| Résultat | `Drawing?` : `null` s'il n'y a pas de brouillon, **ou** si le brouillon ne respecte plus `Drawing.isValid` |
| Dépendances | `DrawingDraftRepository` |
| Échecs | `invalidData`, `storageError`, `unknown` |

Un brouillon hors limites (ancienne version de l'app, fichier abîmé) est ignoré plutôt que de bloquer l'éditeur.

### `SaveDrawingDraftUsecase`

[`save_drawing_draft.usecase.dart`](../../lib/logic/usecases/content/save_drawing_draft/save_drawing_draft.usecase.dart)

| | |
| ------------ | ------------------------------------------------------------ |
| Params | `drawing` : le dessin à garder, ou `null` pour effacer le brouillon |
| Résultat | `void` |
| Dépendances | `DrawingDraftRepository` (`save` ou `clear`) |
| Échecs | `storageError`, `unknown` |

Le brouillon est effacé dès que le dessin est validé ou que l'éditeur est fermé volontairement, pour ne pas ressortir
un dessin abandonné.

## Les contenus de l'utilisateur

### `GetOwnContentsUsecase`

[`get_own_contents.usecase.dart`](../../lib/logic/usecases/content/get_own_contents/get_own_contents.usecase.dart)

**Besoin.** L'utilisateur doit retrouver tout ce qu'il a publié pour le relire ou le supprimer, **y compris ses posts
anonymes**, qu'aucune recherche par auteur ne lui rattache. Le use case lit donc par provenance
(`ContentOrigin.owned`), pas par signature. L'ordre est chronologique, du plus récent au plus ancien : c'est un
historique, pas un fil classé.

| | |
| ------------ | ---------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `List<ContentDetailed>`, **non paginée** : elle ne contient que ce que l'utilisateur a écrit |
| Dépendances | `ContentRepository.getAllDetailedByOrigin` |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `OwnContentsSectionNotifier` (page Paramètres) |

### `DeleteOwnContentUsecase`

[`delete_own_content.usecase.dart`](../../lib/logic/usecases/content/delete_own_content/delete_own_content.usecase.dart)

**Besoin.** Retirer un post regretté avant qu'il ne se propage. Seul un contenu créé sur ce téléphone (`isOwned`)
peut être supprimé ainsi : un contenu reçu disparaîtra selon les règles du stockage. La suppression est **locale** :
les copies déjà transmises ne peuvent pas être rappelées.

| | |
| ------------ | ----------------------------------------------------------- |
| Params | `contentId` |
| Résultat | `void` |
| Dépendances | `ContentRepository`, [`DeleteContentsService`](services.md#deletecontentsservice) |

| Échec | Quand |
| ------------ | ----------------------------------------------------- |
| `notFound` | Aucun contenu avec cet identifiant (déjà supprimé) |
| `notOwned` | Le contenu a été reçu d'un pair |
| `storageError`, `unknown` | Erreur de stockage, ou traduite depuis le service |

Passer par le service garantit que le contenu est mémorisé comme déjà vu : un pair qui en garde une copie ne pourra
pas le faire revenir. C'est l'exemple commenté du [README](README.md#un-exemple-réel-complet--deleteowncontentusecase).

**Appelant.** `DeleteContentButtonNotifier.delete`. En cas de succès, il invalide le fil et la liste « mes contenus »,
puis lance `PurgeOrphanHostedImagesUsecase` sans l'attendre : les photos du post deviennent orphelines et doivent
disparaître de chez l'hébergeur.

### `ClearContentsUsecase`

[`clear_contents.usecase.dart`](../../lib/logic/usecases/content/clear_contents/clear_contents.usecase.dart)

**Besoin.** Repartir d'un téléphone vide. Les réactions, commentaires et traces d'affichage partent avec leurs contenus
(cascade). Ensuite `StorageRepository.releaseFreePages` rend la place au système : sans cela, le fichier de la base
garderait sa taille d'avant le vidage.

| | |
| ------------ | ----------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `void` |
| Dépendances | `ContentRepository.deleteAll`, `StorageRepository.releaseFreePages` |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | Aucun dans `lib/application/` aujourd'hui : il n'est utilisé que par les tests d'intégration |

Contrairement aux autres suppressions, il ne passe pas par `DeleteContentsService` : les contenus vidés **ne sont pas**
mémorisés comme déjà vus, et pourront donc revenir au prochain échange.
