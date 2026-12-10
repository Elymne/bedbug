# Comptes d'hébergeur et images envoyées

L'utilisateur peut publier une photo de son téléphone. Mais BedBug ne transporte jamais de fichier image entre pairs
(voir `MediaContent` dans [01-content-contenus.md](01-content-contenus.md)). La photo est donc envoyée chez un
hébergeur reconnu, **depuis le compte de l'utilisateur**, et seule son adresse voyage.

Pourquoi le compte de l'utilisateur ? Pour que la responsabilité et la modération de l'image restent chez l'hébergeur,
et chez celui qui l'a publiée.

Code : [`lib/infra/resources/image_host/`](../../lib/infra/resources/image_host/). Lecture et écriture :
[../repositories/](../repositories/). L'envoi lui-même passe par le gateway `ImageHostGateway`.

```mermaid
erDiagram
    IMAGE_HOST_ACCOUNT ||..o{ UPLOADED_IMAGE : "même kind"
    CONTENT |o..o{ UPLOADED_IMAGE : "contentId, null avant publication"
```

## `ImageHostKind`

[`image_host_kind.enum.dart`](../../lib/infra/resources/image_host/image_host_account/image_host_kind.enum.dart).
Les hébergeurs connus. Pour l'instant, une seule valeur : `imgur` (0), connecté par OAuth 2. La liste est faite pour
grandir : chaque valeur correspond à une implémentation de `ImageHostGateway`.

## `ImageHostAccount`

Fichier : [`image_host_account.value_object.dart`](../../lib/infra/resources/image_host/image_host_account/image_host_account.value_object.dart).

L'utilisateur se connecte sur la page de l'hébergeur : l'app ne voit **jamais** son mot de passe, seulement un jeton
d'accès. Un seul compte par hébergeur, remplacé en entier à chaque connexion : c'est un value object.

| Champ         | Type            | Sens                                                          |
| ------------- | --------------- | ------------------------------------------------------------- |
| `kind`        | `ImageHostKind` | Hébergeur                                                     |
| `accountId`   | `String`        | Identifiant du compte chez l'hébergeur                        |
| `username`    | `String`        | Pseudo chez l'hébergeur, affiché et utilisé pour le lien vers le compte |
| `accessToken` | `String`        | Jeton d'accès. **Secret**                                     |
| `expiresAt`   | `DateTime`      | Date où l'hébergeur cesse d'accepter le jeton                 |

Le jeton permet d'envoyer des images au nom de l'utilisateur. Il n'est jamais journalisé ni transmis aux pairs, et
`toString` ne l'affiche pas. Le compte n'est pas dans SQLite mais dans le stockage sécurisé du téléphone, chiffré
(implémentation `…repository.secure_storage.dart`).

### `ImageHostAccount.isExpired(expiresAt, now)`

Vrai dès que `now` atteint `expiresAt`. L'app vérifie avant d'envoyer, plutôt que d'attendre le refus de l'hébergeur.

`copyWith(expiresAt:)` sert surtout à marquer un compte expiré quand l'hébergeur refuse son jeton plus tôt que prévu :
le compte est gardé, pour afficher son pseudo et proposer de se reconnecter, mais n'est plus utilisé.

L'app garde un jeton au plus `imageHostAccountMaxLifetime` (30 jours, dans la config du gateway), quelle que soit la
durée annoncée : un jeton oublié sur un téléphone perdu ne sert pas indéfiniment.

## `UploadedImage`

Fichier : [`uploaded_image.entity.dart`](../../lib/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart).

Une image envoyée resterait en ligne indéfiniment, visible chez tous les pairs qui ont reçu son adresse. L'app garde
donc une trace de chaque envoi, pour pouvoir supprimer l'image chez l'hébergeur quand elle ne sert plus.

| Champ          | Type            | Sens                                                              |
| -------------- | --------------- | ----------------------------------------------------------------- |
| `createdAt`    | `DateTime`      | Date de l'envoi                                                   |
| `updatedAt`    | `DateTime`      | Date du rattachement au contenu                                   |
| `kind`         | `ImageHostKind` | Hébergeur                                                         |
| `url`          | `String`        | Adresse publique, mise dans le contenu et transmise aux pairs     |
| `deleteHandle` | `String`        | Code de suppression. **Secret** : qui l'a peut supprimer l'image  |
| `contentId`    | `String?`       | Contenu publié avec l'image, `null` tant qu'il n'est pas publié   |

`deleteHandle` reste sur le téléphone de l'auteur, n'est jamais transmis, et n'apparaît pas dans `toString`.

### Le cycle de vie d'un envoi

```mermaid
stateDiagram-v2
    [*] --> Envoyee : photo choisie
    Envoyee --> Publiee : contenu publié, contentId rempli
    Envoyee --> Orpheline : jamais publiée à temps
    Publiee --> Orpheline : contenu supprimé
    Orpheline --> [*] : supprimée chez l'hébergeur, puis oubliée
```

`contentId` n'a pas de clé étrangère : quand le contenu disparaît (suppression, nettoyage, domaine refusé), la trace
doit rester pour qu'on sache quoi supprimer en ligne. `PurgeOrphanHostedImagesUsecase` rattrape ensuite tous les envois
orphelins, au démarrage et après une suppression. Un envoi n'est oublié qu'une fois l'image réellement supprimée chez
l'hébergeur. Voir [../usecases/](../usecases/).

## Lien avec la marque d'installation

Le stockage sécurisé d'iOS survit à la désinstallation de l'app. Sans précaution, un compte d'hébergeur reviendrait
après une réinstallation. La marque d'installation (voir [08-settings.md](08-settings.md)) permet de détecter ce cas et
d'oublier ces comptes (`ForgetPreviousInstallAccountsUsecase`).
