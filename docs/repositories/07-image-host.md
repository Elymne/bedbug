# Scope `image_host`

BedBug ne transporte que des adresses : une photo publiée est d'abord envoyée chez un hébergeur (Imgur aujourd'hui),
depuis le compte de l'utilisateur. Ce scope garde deux choses : le compte de l'utilisateur chez chaque hébergeur, et la
trace de chaque image envoyée. Retour au [sommaire](README.md). Les champs des objets sont dans
[../entites/](../entites/).

| Repository | Stockage | Pourquoi ce stockage |
| ---------------------------- | ----------------------------------- | -------------------------------------------- |
| `ImageHostAccountRepository` | `flutter_secure_storage` (Keystore, Keychain) | Le compte porte un jeton secret |
| `UploadedImageRepository` | drift, table `uploaded_images` | Doit être joint aux contenus pour trouver les orphelins |

## `ImageHostAccountRepository`

Fichiers :
[`image_host_account.repository.dart`](../../lib/infra/resources/image_host/image_host_account/image_host_account.repository.dart),
[`image_host_account.repository.secure_storage.dart`](../../lib/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart),
[`image_host_account.mapper.secure_storage.dart`](../../lib/infra/resources/image_host/image_host_account/image_host_account.mapper.secure_storage.dart).

Un compte au plus par hébergeur, toujours remplacé en entier : c'est un value object (`ImageHostAccount`), sans
identité. Il contient un jeton d'accès qui permet d'envoyer des images au nom de l'utilisateur. Ce jeton ne doit jamais
être journalisé, transmis aux pairs, ni sortir de l'appareil.

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ----------- | ------------------------------------------------------------ | ------------------------------------------------- |
| `getAll` | Tous les comptes, expirés compris, dans l'ordre de `ImageHostKind` | `GetImageHostsUsecase`, `VerifyImageHostAccountsUsecase` |
| `get` | Le compte d'un hébergeur, ou `null` | `UploadImageUsecase` |
| `save` | Enregistre ou remplace le compte d'un hébergeur | `ConnectImageHostUsecase`, `UploadImageUsecase`, `VerifyImageHostAccountsUsecase` |
| `delete` | Oublie le compte d'un hébergeur et son jeton | `DisconnectImageHostUsecase` |
| `deleteAll` | Oublie tous les comptes | `ForgetPreviousInstallAccountsUsecase` |

`getAll` garde les comptes expirés : l'utilisateur doit voir qu'un compte est associé mais qu'il faut se reconnecter.
C'est aussi pour ça que `UploadImageUsecase` et `VerifyImageHostAccountsUsecase` appellent `save` : quand l'hébergeur
refuse un jeton avant sa date, le compte est réenregistré avec une expiration à maintenant, au lieu d'être supprimé.

### Pourquoi pas la base SQLite

Le fichier SQLite n'est pas chiffré. Le jeton va donc dans le stockage chiffré du système, via
`flutter_secure_storage` :

- **Android** : la clé de chiffrement vit dans le Keystore. Le fichier chiffré
  (`FlutterSecureStorage.xml`, dans les préférences) est exclu des sauvegardes par
  [`backup_rules.xml`](../../android/app/src/main/res/xml/backup_rules.xml) et
  [`data_extraction_rules.xml`](../../android/app/src/main/res/xml/data_extraction_rules.xml). Restauré sur un autre
  téléphone, il serait de toute façon illisible.
- **iOS** : le provider règle `KeychainAccessibility.first_unlock_this_device`. Le jeton n'est lisible qu'après le
  premier déverrouillage depuis le démarrage, et reste sur cet appareil : ni synchronisé par iCloud, ni restauré
  ailleurs.

Le Keychain iOS survit à la désinstallation de l'app. C'est ce qui a rendu nécessaire la marque d'installation (voir
[04-settings.md](04-settings.md#installmarkerrepository)).

### L'implémentation

- Chaque compte est écrit sous une clé `image_host_account.<value>`, construite sur la `value` entière de
  `ImageHostKind`, pas sur son nom : un renommage de l'enum ne perd pas les comptes.
- Le mapper écrit le compte entier en JSON sous cette clé (le stockage chiffré ne garde que des chaînes). Un JSON
  illisible ou un hébergeur inconnu lève une `DataException`.
- `deleteAll` supprime les clés une à une, au lieu de vider tout le stockage chiffré, qui peut garder d'autres secrets.
- Chaque méthode passe par `guardSecureStorage`
  ([`secure_storage.guard.dart`](../../lib/infra/resources/secure_storage.guard.dart)) : les `PlatformException` du
  système deviennent des `DatasourceException`, comme avec `guardDrift`.

## `UploadedImageRepository`

Fichiers :
[`uploaded_image.repository.dart`](../../lib/infra/resources/image_host/uploaded_image/uploaded_image.repository.dart),
[`uploaded_image.repository.drift.dart`](../../lib/infra/resources/image_host/uploaded_image/uploaded_image.repository.drift.dart),
[`uploaded_image.mapper.drift.dart`](../../lib/infra/resources/image_host/uploaded_image/uploaded_image.mapper.drift.dart).

Chaque image envoyée est gardée avec son `delete_handle`, le code qui permet de la supprimer chez l'hébergeur. C'est la
**seule** trace de ce code : sans elle, une image abandonnée resterait en ligne pour toujours. La ligne vit donc jusqu'à
ce que l'image soit supprimée chez l'hébergeur.

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ----------------- | ------------------------------------------------------------ | ---------------------------------------------------- |
| `save` | Enregistre un envoi, sans contenu tant qu'il n'est pas publié | `UploadImageUsecase` |
| `getById` | Un envoi, ou `null` | `RemoveUploadedImageUsecase` |
| `attachToContent` | Rattache des envois au contenu qui vient d'être publié | `SaveContentUsecase` |
| `getOrphans` | Les envois dont l'image doit être supprimée chez l'hébergeur | `PurgeOrphanHostedImagesUsecase` |
| `deleteMany` | Oublie des envois, une fois leur image supprimée | `PurgeOrphanHostedImagesUsecase`, `RemoveUploadedImageUsecase` |

### La vie d'un envoi

```mermaid
stateDiagram-v2
    [*] --> NonPublie: save (content_id nul)
    NonPublie --> Publie: attachToContent
    NonPublie --> Orphelin: plus de 24 h sans publication
    NonPublie --> [*]: retirée du formulaire, puis deleteMany
    Publie --> Orphelin: le contenu est supprimé
    Orphelin --> [*]: supprimée chez l'hébergeur, puis deleteMany
```

### Trouver les orphelins sans toucher aux suppressions

Un contenu peut disparaître de plusieurs façons : suppression par l'utilisateur, limite de stockage, domaine non fiable,
vidage complet. Plutôt que de modifier chacune, `PurgeOrphanHostedImagesUsecase` rattrape après coup tous les orphelins.
Il est lancé au démarrage et après la suppression d'un contenu.

C'est pour ça que `uploaded_images.content_id` n'a **pas** de clé étrangère : la ligne doit survivre à son contenu.
`getOrphans` les trouve par une jointure à gauche :

```dart
_database.select(uploadedImages).join([
  leftOuterJoin(contents, contents.id.equalsExp(uploadedImages.contentId), useColumns: false),
])..where(
  (uploadedImages.contentId.isNotNull() & contents.id.isNull()) |
      (uploadedImages.contentId.isNull() &
          uploadedImages.createdAt.isSmallerThanValue(unpublishedBefore.millisecondsSinceEpoch)),
);
```

Deux cas d'orphelin :

1. Rattaché à un contenu qui ne répond plus à la jointure : le contenu a été supprimé.
2. Jamais rattaché, et envoyé avant `unpublishedBefore` : la création a été abandonnée, ou l'app fermée en route. Le
   délai est `unpublishedImageLifetime` (24 h), dans
   [`purge_orphan_hosted_images.config.dart`](../../lib/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.config.dart).

Les plus anciens passent en premier : ce sont ceux qui attendent depuis le plus longtemps. Un envoi n'est oublié
(`deleteMany`) qu'une fois son image supprimée chez l'hébergeur. Si l'hébergeur est injoignable, l'envoi reste, et la
purge réessaiera.

Cette table est la seule ajoutée par une migration (version 2, voir
[01-base.md](01-base.md#les-versions-du-schéma-et-les-migrations)).
