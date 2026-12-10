# Scope `image_host` : envoyer une photo, et la retirer

BedBug ne transporte que des adresses. Une photo publiée doit donc être en ligne chez un hébergeur reconnu (Imgur
aujourd'hui), qui la stocke, la modère et en répond. Deux principes guident tout ce scope :

- **La photo part du compte de son auteur**, jamais d'un compte de l'app : c'est lui qui en répond devant
  l'hébergeur. Se connecter est donc obligatoire avant le premier envoi.
- **Rien ne doit rester en ligne sans raison.** Chaque envoi est gardé sur le téléphone (`UploadedImage`) avec son
  code de suppression. Une photo retirée du formulaire, jamais publiée, ou dont le post a disparu, est supprimée chez
  l'hébergeur.

Les deux ressources (`ImageHostAccount`, gardé chiffré ; `UploadedImage`, en base) sont décrites dans
[`../entites/`](../entites/). Le gateway (`ImageHostGateway`, une implémentation par hébergeur, réunies par
`ImageHostRegistry`) est dans
[`lib/infra/gateways/image_host/image_host/`](../../lib/infra/gateways/image_host/image_host/).

Dossier : [`lib/logic/usecases/image_host/`](../../lib/logic/usecases/image_host/).

| Use case | En une ligne | Appelé par |
| --------------------------------------- | ------------------------------------------------------------ | ----------------------------------------------------- |
| `GetImageHostsUsecase` | Chaque hébergeur et le compte associé | `ImageHostsSectionNotifier`, `MediaUploadButtonNotifier` |
| `ConnectImageHostUsecase` | Se connecter (ou créer son compte) chez un hébergeur | `ImageHostsSectionNotifier`, `MediaUploadButtonNotifier` |
| `DisconnectImageHostUsecase` | Oublier le compte et son jeton | `ImageHostsSectionNotifier` |
| `VerifyImageHostAccountsUsecase` | Détecter un jeton révoqué avant sa date | `ImageHostsSectionNotifier` |
| `UploadImageUsecase` | Choisir, nettoyer et envoyer une photo | `MediaUploadButtonNotifier` |
| `RemoveUploadedImageUsecase` | Supprimer une photo retirée du formulaire | `CreateFormNotifier` |
| `PurgeOrphanHostedImagesUsecase` | Rattraper toutes les photos qui ne servent plus | `SplashNotifier`, `DeleteContentButtonNotifier` |
| `ForgetPreviousInstallAccountsUsecase` | Oublier les comptes d'une installation précédente (iOS) | `SplashNotifier` |

## La vie d'une photo

```mermaid
sequenceDiagram
  participant B as MediaUploadButtonNotifier
  participant U as UploadImageUsecase
  participant P as PhotoPickerGateway
  participant Z as ImageSanitizerGateway
  participant H as ImageHostGateway
  participant R as UploadedImageRepository
  participant F as CreateFormNotifier
  participant S as SaveContentUsecase
  participant G as PurgeOrphanHostedImagesUsecase

  B->>U: UploadImageParams(kind)
  U->>U: hébergeur disponible ? compte présent ? jeton valide ?
  U->>P: pick()
  P-->>U: octets bruts (GPS compris)
  U->>Z: sanitize (réencodage sans métadonnées)
  U->>H: upload(account, bytes, format)
  H-->>U: HostedImage(url, deleteHandle)
  U->>R: save(UploadedImage sans contenu)
  U-->>B: UploadedImage
  B->>F: addUploadedImage (l'URL entre dans le formulaire)
  alt l'utilisateur publie
    F->>S: SaveContentParams(content, uploadedImageIds)
    S->>R: attachToContent(ids, content.id)
  else il retire la photo
    F->>F: RemoveUploadedImageUsecase (supprimée tout de suite)
  else il abandonne
    Note over R: l'envoi reste sans contenu
    G->>R: getOrphans(il y a plus de 24 h)
    G->>H: delete(deleteHandle)
    G->>R: deleteMany(ids supprimés)
  end
```

### `UploadImageUsecase`

[`upload_image.usecase.dart`](../../lib/logic/usecases/image_host/upload_image/upload_image.usecase.dart)

**Besoin.** Faire choisir une photo, la nettoyer, l'envoyer depuis le compte de l'utilisateur, et garder la trace de
l'envoi.

**Les étapes, dans l'ordre :**

1. **Vérifier le compte avant d'ouvrir la galerie** : l'utilisateur n'a pas à choisir une photo qui ne pourra pas
   partir. Le jeton est jugé expiré par `ImageHostAccount.isExpired`.
2. **Choisir** la photo (`PhotoPickerGateway.pick`). `null` = galerie fermée.
3. **Préparer** la photo. Le format est toujours lu sur les octets (`MediaFileFormat.detect`), jamais supposé :
   - une vidéo est refusée ;
   - un GIF part tel quel : le réencoder lui ferait perdre son animation, et le format ne porte pas de GPS ;
   - un PNG reste un PNG, pour garder sa transparence ;
   - tout le reste (JPEG, WebP, HEIC des iPhone) devient un JPEG ;
   - le résultat du réencodage est revérifié : s'il n'a pas le format attendu, la photo est refusée.
4. **Envoyer** chez l'hébergeur. Si l'hébergeur refuse le jeton (`unauthorized`), le compte est marqué expiré tout de
   suite (il reste affiché, avec son pseudo, pour proposer de se reconnecter).
5. **Garder la trace** (`UploadedImageRepository.save`). Si elle ne peut pas être gardée, la photo est **aussitôt
   supprimée** chez l'hébergeur : en ligne sans trace, plus rien ne permettrait de la supprimer.

| | |
| ------------ | ---------------------------------------------------------------------------------------------- |
| Params | `kind` (l'hébergeur) |
| Résultat | `UploadedImage` (identifiant, URL publique ; `contentId` nul jusqu'à la publication) |
| Dépendances | `ImageHostRegistry`, `ImageHostAccountRepository`, `PhotoPickerGateway`, `ImageSanitizerGateway`, `UploadedImageRepository` |

| Échec | Quand |
| ---------------------- | -------------------------------------------------------------------- |
| `unavailable` | Ce build n'a pas d'identifiant d'app pour cet hébergeur |
| `notConnected` | Aucun compte associé |
| `reconnectionRequired` | Jeton expiré d'après sa date, ou refusé par l'hébergeur |
| `cancelled` | Galerie fermée sans choix : rien à signaler |
| `accessDenied` | Accès à la galerie refusé |
| `unreadableImage` | Pas une photo lisible (vidéo, réencodage raté, erreur du sanitizer ou du picker) |
| `network`, `rateLimited`, `rejected`, `hostError` | Réponse de l'hébergeur |
| `storageError` | La trace n'a pas pu être gardée (la photo a été retirée de chez l'hébergeur) |
| `unknown` | Erreur imprévue |

**Appelant.** `MediaUploadButtonNotifier.upload`. En cas de succès, il passe l'envoi à
`CreateFormNotifier.addUploadedImage`. Sur `notConnected` ou `reconnectionRequired`, il relit les hébergeurs ; sur
`reconnectionRequired`, il propose `reconnect`, qui appelle `ConnectImageHostUsecase`.

### `RemoveUploadedImageUsecase`

[`remove_uploaded_image.usecase.dart`](../../lib/logic/usecases/image_host/remove_uploaded_image/remove_uploaded_image.usecase.dart)

**Besoin.** Une photo envoyée puis retirée du formulaire ne sera jamais publiée : elle ne doit pas rester en ligne.
Elle est supprimée tout de suite, sans attendre l'abandon du formulaire.

**Règle notable : le retrait réussit toujours pour l'utilisateur.** Si l'hébergeur ne répond pas, ou n'est pas
disponible dans ce build, le use case rend un succès : l'envoi reste gardé sans contenu, et la purge s'en chargera
après 24 heures. L'envoi n'est oublié qu'**après** la suppression chez l'hébergeur : c'est sa seule trace.

| | |
| ------------ | ----------------------------------------------------- |
| Params | `uploadedImageId` |
| Résultat | `void` (aussi quand l'envoi est inconnu) |
| Dépendances | `ImageHostRegistry`, `UploadedImageRepository` |

| Échec | Quand |
| ------------------ | ----------------------------------------------------------------------------- |
| `alreadyPublished` | L'envoi est rattaché à un contenu : il part avec la suppression du contenu |
| `invalidData`, `storageError`, `unknown` | Erreurs de stockage ou imprévues |

**Appelant.** `CreateFormNotifier`, sans attendre le résultat : quand l'utilisateur retire un média envoyé
(`removeMediaUrl`), ou quand une photo arrive alors que les médias sont déjà au complet (`addUploadedImage`).

### `PurgeOrphanHostedImagesUsecase`

[`purge_orphan_hosted_images.usecase.dart`](../../lib/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.usecase.dart)

**Besoin.** Une photo publiée doit disparaître de chez l'hébergeur quand son post disparaît, **quelle que soit la
raison** : suppression par l'utilisateur, limite de stockage, domaine non fiable. Plutôt que de modifier chacune de
ces suppressions, ce use case rattrape après coup tous les envois orphelins :

- rattachés à un contenu qui n'existe plus ;
- jamais rattachés depuis plus de `unpublishedImageLifetime` (24 heures), le temps de finir un post repris plus tard.

**Règles notables.**

- La suppression demande le réseau et peut échouer. Un envoi n'est oublié qu'une fois son image supprimée ; les
  autres attendent le prochain passage.
- Les images sont supprimées une à une (l'hébergeur n'a pas de suppression groupée). Un hébergeur injoignable ou
  saturé (`network`, `rateLimited`) est laissé de côté pour ce passage : ses autres images échoueraient pareil.
- Les envois supprimés sont oubliés en une seule requête, à la fin.
- La suppression utilise le **code de suppression** de l'envoi, pas le jeton du compte : un post supprimé après la
  déconnexion disparaît quand même de chez l'hébergeur.

| | |
| ------------ | --------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `int` : nombre d'images supprimées |
| Dépendances | `ImageHostRegistry`, `UploadedImageRepository` |
| Config | `unpublishedImageLifetime = 24 h` |
| Échecs | `invalidData`, `storageError`, `unknown` |

**Appelants.** `SplashNotifier` à chaque démarrage, sans l'attendre. `DeleteContentButtonNotifier` après la
suppression d'un post, sans l'attendre non plus.

## Les comptes

### `ConnectImageHostUsecase`

[`connect_image_host.usecase.dart`](../../lib/logic/usecases/image_host/connect_image_host/connect_image_host.usecase.dart)

**Besoin.** Obtenir un jeton d'accès au compte de l'utilisateur. Il se connecte sur la page de l'hébergeur (OAuth) :
l'app ne voit jamais son mot de passe. Cette page propose aussi l'inscription : la connexion sert de création de compte.
Une nouvelle connexion remplace le compte précédent du même hébergeur.

L'hébergeur est vérifié **avant** d'ouvrir sa page : sans identifiant d'app, la page refuserait la connexion après
que l'utilisateur a tapé son mot de passe.

| | |
| ------------ | ----------------------------------------------------------- |
| Params | `kind` |
| Résultat | `ImageHostAccount`, enregistré dans le stockage chiffré |
| Dépendances | `ImageHostRegistry`, `ImageHostAccountRepository` |

| Échec | Quand |
| ------------------------------------- | -------------------------------------------------------------- |
| `unavailable` | Pas d'identifiant d'app dans ce build |
| `cancelled` | Page fermée sans aller au bout : rien à signaler, pas même dans la console |
| `network`, `rateLimited`, `hostError` | Réponse de l'hébergeur (`unauthorized`, `rejected`, `unknown` → `hostError`) |
| `storageError`, `unknown` | Stockage chiffré, erreur imprévue |

**Appelants.** `ImageHostsSectionNotifier.connect` (paramètres) et `MediaUploadButtonNotifier.reconnect` (depuis le
formulaire, après un jeton refusé).

### `DisconnectImageHostUsecase`

[`disconnect_image_host.usecase.dart`](../../lib/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.usecase.dart)

**Besoin.** L'utilisateur doit pouvoir retirer à tout moment l'accès donné à l'app. Le compte et son jeton sont
oubliés ; les images déjà envoyées restent supprimables par leur code de suppression. Retirer l'autorisation côté
hébergeur se fait depuis la page du compte, que l'app propose à côté.

| | |
| ------------ | ---------------------------------------------------- |
| Params | `kind` |
| Résultat | `void` (sans effet si l'utilisateur n'était pas connecté) |
| Dépendances | `ImageHostAccountRepository.delete` |
| Échecs | `storageError`, `unknown` |
| Appelant | `ImageHostsSectionNotifier.disconnect` |

### `GetImageHostsUsecase`

[`get_image_hosts.usecase.dart`](../../lib/logic/usecases/image_host/get_image_hosts/get_image_hosts.usecase.dart)

**Besoin.** Les paramètres présentent **tous** les hébergeurs connus, connectés ou non : pour choisir, créer son
compte, retrouver ses images, ou se reconnecter. Le formulaire de création s'en sert pour savoir si un hébergeur est
prêt à recevoir une photo.

| | |
| ------------ | ------------------------------------------------------------------------------------ |
| Params | `NoParams` |
| Résultat | `List<ImageHostOverview>` : `kind`, `isAvailable`, `signUpUrl`, `account`, `accountUrl`, `isExpired` |
| Dépendances | `ImageHostRegistry`, `ImageHostAccountRepository.getAll` (une seule lecture du stockage chiffré) |
| Échecs | `invalidData`, `storageError`, `unknown` |

`ImageHostOverview` est un type propre à ce use case, dans `get_image_hosts.result.dart`.

**Appelants.** `ImageHostsSectionNotifier` (page des hébergeurs) et `MediaUploadButtonNotifier`, qui retient le premier
hébergeur dont le compte est utilisable. Si la lecture échoue, le bouton d'envoi est simplement masqué : coller une
adresse à la main reste possible.

### `VerifyImageHostAccountsUsecase`

[`verify_image_host_accounts.usecase.dart`](../../lib/logic/usecases/image_host/verify_image_host_accounts/verify_image_host_accounts.usecase.dart)

**Besoin.** La date d'expiration gardée ne suffit pas : l'utilisateur peut retirer l'accès depuis son compte, et le
jeton est alors refusé bien avant sa date. Sans cette vérification, les paramètres afficheraient un compte connecté
qui ne peut plus rien envoyer.

**Règles notables.**

- **Seul un refus explicite** (`unauthorized`) marque un compte expiré. L'app sert souvent sans internet : une panne
  ne doit jamais déconnecter l'utilisateur.
- Chaque vérification consomme le quota d'appels de l'app, **partagé par tous ses utilisateurs**. Elle n'est donc
  lancée qu'à l'ouverture de la page des hébergeurs, et seulement pour les comptes encore valides d'après leur date.
- Les comptes sont vérifiés un par un : un hébergeur injoignable ne bloque pas les autres.

| | |
| ------------ | ------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `int` : nombre de comptes marqués expirés |
| Dépendances | `ImageHostRegistry`, `ImageHostAccountRepository` |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `ImageHostsSectionNotifier.build`, lancé sans être attendu après le premier affichage |

### `ForgetPreviousInstallAccountsUsecase`

[`forget_previous_install_accounts.usecase.dart`](../../lib/logic/usecases/image_host/forget_previous_install_accounts/forget_previous_install_accounts.usecase.dart)

**Besoin.** Sur iOS, le Keychain survit à la désinstallation : une réinstallation retrouverait le compte Imgur alors
que tous les contenus ont disparu. Android efface déjà tout à la désinstallation. Ce use case aligne iOS sur Android.

**Règle notable : l'ordre.** Les comptes sont oubliés, **puis** la marque d'installation est posée. Si l'oubli échoue,
la marque reste absente et le nettoyage est retenté au démarrage suivant. Une fois la marque posée, le use case ne
fait plus rien.

| | |
| ------------ | -------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `void` |
| Dépendances | `ImageHostAccountRepository.deleteAll`, `InstallMarkerRepository` (`isMarked`, `mark`) |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `SplashNotifier`, à chaque démarrage |
