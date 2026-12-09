# Les interfaces

Ce document explique pourquoi chaque repository et chaque gateway est déclaré deux fois : une interface, puis une
implémentation nommée d'après sa technologie. Il liste aussi tous les gateways de l'app.

Les règles sont dans [CLAUDE.md](../../CLAUDE.md), sections « Repositories », « Gateways » et « Riverpod ».

## Repository ou gateway ?

Les deux donnent accès à quelque chose qui n'est pas de la logique métier. La différence, c'est **à qui appartient la
donnée** :

| | Repository | Gateway |
| --------------- | ---------------------------------------------- | -------------------------------------------------- |
| Où vit la donnée | Chez l'app : base SQLite, préférences, stockage chiffré | Ailleurs : un site web, Imgur, la galerie, un autre téléphone |
| Dossier | `infra/resources/<scope>/<ressource>/` | `infra/gateways/<source>/<gateway>/` |
| Exceptions | `DataException`, `DatasourceException` | les siennes, dans `<gateway>.exception.dart` |
| Exemple | `ContentRepository` | `OgMetadataGateway` |

## Pourquoi une interface

Une interface comme `ContentRepository` ne contient que des signatures. Le use case ne connaît qu'elle :

```dart
class SaveContentUsecase extends Usecase<SaveContentParams, SaveContentFailure, Content> {
  SaveContentUsecase(this._contentRepository, this._uploadedImageRepository, this._errorLogRepository);

  final ContentRepository _contentRepository;
  // ...
}
```

Le use case ne sait pas que derrière, il y a drift et SQLite. Cela sert à trois choses :

1. **Changer de technologie sans toucher au métier.** Les données ont été migrées de Hive vers drift : seuls les
   fichiers `.repository.drift.dart` ont été écrits, les use cases n'ont pas bougé.
2. **Tester.** Dans un test, on peut brancher un faux à la place du vrai (voir plus bas).
3. **Lire le contrat.** L'interface dit ce qu'on peut faire avec une donnée, sans le bruit du SQL.

Une interface n'impose pas de forme commune : pas de classe `Repository<T>` avec un CRUD obligatoire. Un repository ne
déclare que ce dont sa donnée a besoin. Par exemple `InstallMarkerRepository` n'a que `isMarked` et `mark`.

## L'implémentation porte le nom de sa technologie

L'implémentation est préfixée par la technologie dont elle dépend, et son fichier en porte le suffixe :

| Interface | Implémentation | Fichier |
| ----------------------------- | ------------------------------------------- | -------------------------------------------------------- |
| `ContentRepository` | `DriftContentRepository` | `content.repository.drift.dart` |
| `ImageHostAccountRepository` | `SecureStorageImageHostAccountRepository` | `image_host_account.repository.secure_storage.dart` |
| `InstallMarkerRepository` | `SharedPreferencesInstallMarkerRepository` | `install_marker.repository.shared_preferences.dart` |
| `MediaHttpGateway` | `DioMediaHttpGateway` | `media_http.gateway.dio.dart` |
| `PeerLinkGateway` | `BlePeerLinkGateway` | `peer_link.gateway.ble.dart` |

Pourquoi pas `LocalContentRepository` ou `RemoteMediaGateway` ? Parce que « local » ou « remote » ne dit pas ce qu'il
faut installer, ni ce qui casse si on change de plugin. `GalMediaGalleryGateway` le dit tout de suite.

Presque tous les repositories sont en drift. Deux exceptions, pour de bonnes raisons :

- `SecureStorageImageHostAccountRepository` garde les jetons Imgur chiffrés par le système (Keystore Android, Keychain
  iOS), pas en clair dans SQLite.
- `SharedPreferencesInstallMarkerRepository` pose une marque qui disparaît à la désinstallation : son absence révèle une
  installation neuve, et permet d'oublier les comptes restés dans le Keychain iOS.

Le détail de chaque repository est dans [../repositories/](../repositories/).

## L'injection par les providers Riverpod

Chaque implémentation est déclarée avec un provider, juste avant sa classe. Le provider est **typé par l'interface**,
mais **construit l'implémentation** :

```dart
final contentRepositoryProvider = Provider<ContentRepository>((ref) {
  return DriftContentRepository(ref.read(appDatabaseProvider));
});
```

Le use case, lui, reçoit ses dépendances dans son constructeur, et son provider les lit :

```dart
final saveContentUsecaseProvider = Provider<SaveContentUsecase>((ref) {
  return SaveContentUsecase(
    ref.read(contentRepositoryProvider),
    ref.read(uploadedImageRepositoryProvider),
    ref.read(errorLogRepositoryProvider),
  );
});
```

Et un notifier lit le use case :

```dart
late final _saveContentUsecase = ref.read(saveContentUsecaseProvider);
```

On obtient une chaîne de providers qui part de `appDatabaseProvider` et remonte jusqu'aux écrans :

```mermaid
flowchart LR
  db["appDatabaseProvider<br/>AppDatabase"]
  repo["contentRepositoryProvider<br/>ContentRepository"]
  uc["saveContentUsecaseProvider<br/>SaveContentUsecase"]
  notif["createPublishingNotifierProvider<br/>CreatePublishingNotifier"]
  db --> repo --> uc --> notif
```

On utilise toujours `ref.read` pour injecter, jamais `ref.watch` : une dépendance est construite une fois, elle ne doit
pas reconstruire ce qui l'utilise.

Pourquoi des providers et pas un conteneur d'injection à part ? Riverpod gère déjà l'état des écrans. S'en servir aussi
pour l'injection évite une seconde librairie, et surtout permet de **tout remplacer au même endroit** dans les tests.

## Remplacer une implémentation dans les tests

Riverpod permet de surcharger n'importe quel provider. Les tests s'en servent à trois niveaux.

### La base en mémoire

`test/helpers/drift_test_helper.dart` remplace la base sur disque par une base SQLite en mémoire, neuve pour chaque
test :

```dart
Override testDatabaseOverride() {
  return appDatabaseProvider.overrideWith((ref) {
    final database = AppDatabase(NativeDatabase.memory(setup: configureSqlite));
    ref.onDispose(database.close);
    return database;
  });
}
```

`createTestContainer()` crée un conteneur de providers avec cette surcharge. Les tests d'intégration lisent alors le
**vrai** use case, avec les **vrais** repositories, sur une base jetable :

```dart
container = createTestContainer();
final saveUsecase = container.read(saveContentUsecaseProvider);
```

C'est le cas de `test/integration/save_content_usecase_test.dart`. Pourquoi pas des mocks de repositories ? Parce que
les jointures, les tris et les cascades sont en SQL : un mock ne testerait rien de tout ça.

### Les faux gateways

Un gateway parle au réseau, au Bluetooth ou à un plugin natif : rien de tout ça n'existe pendant un test. On le remplace
par un faux, qui implémente la même interface :

```dart
container = createTestContainer(
  overrides: [
    imageHostRegistryProvider.overrideWithValue(ImageHostRegistry([imgur])),
    photoPickerGatewayProvider.overrideWithValue(FakePhotoPickerGateway(photo: fakeJpeg(1))),
    imageSanitizerGatewayProvider.overrideWithValue(FakeImageSanitizerGateway()),
  ],
);
```

(extrait de `test/integration/create_form_upload_test.dart`). Les faux sont dans `test/helpers/` :

| Faux | Remplace |
| ------------------------------------ | ---------------------------------------------------------------------- |
| `FakeImageHostGateway` | Imgur : on règle à la main ses pannes et ses réponses |
| `FakePhotoPickerGateway` | Le sélecteur de photo du système |
| `FakeImageSanitizerGateway` | Le nettoyage des photos |
| `InMemoryExchangeTransportGateway` | La connexion BLE : `pair()` relie deux extrémités en mémoire |
| `FakeErrorLogRepository` | Le journal des erreurs, pour un use case construit à la main |

### Les faux use cases

Pour tester un écran, on peut aller plus haut et remplacer un use case. `test/widget/create_screen_test.dart` déclare
`_FakeSaveContentUsecase implements SaveContentUsecase` et le branche avec
`saveContentUsecaseProvider.overrideWithValue(...)`. L'écran est testé sans base du tout. `test/helpers/pump_app.dart`
monte un widget avec la localisation et les surcharges voulues.

## Les gateways de l'app

| Source | Interface | Rôle | Implémentation(s) |
| --------------- | ----------------------------- | ------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| `exchange` | `PeerLinkGateway` | Trouver les téléphones proches, s'y connecter, signaler connexions et échecs | `BlePeerLinkGateway` (service Android en Kotlin) |
| `exchange` | `ExchangeTransportGateway` | Le tuyau d'octets d'une connexion, dans les deux sens | `BleExchangeTransportGateway` |
| `exchange` | `ExchangeFrameCodecGateway` | Mettre une trame en octets : `[type][longueur][charge utile]` | `BinaryExchangeFrameCodecGateway` |
| `exchange` | `ExchangeFrameDecoderGateway` | Reconstituer les trames à partir de morceaux d'octets reçus | `BinaryExchangeFrameDecoderGateway` |
| `exchange` | `ExchangeCodecGateway` | Mettre en octets l'offre, la demande et le lot de contenus | `JsonZlibExchangeCodecGateway` (JSON compressé zlib) |
| `image_host` | `ImageHostGateway` | Se connecter à un hébergeur d'images, envoyer, vérifier, supprimer une photo | `ImgurImageHostGateway` (OAuth 2 + API Imgur avec Dio) |
| `media` | `MediaHttpGateway` | Télécharger un média, sans jamais suivre une redirection | `DioMediaHttpGateway` |
| `media` | `MediaGalleryGateway` | Enregistrer un média dans la galerie du téléphone | `GalMediaGalleryGateway` |
| `media` | `PhotoPickerGateway` | Choisir une photo dans la galerie | `ImagePickerPhotoPickerGateway` |
| `media` | `ImageSanitizerGateway` | Réencoder une photo sans ses métadonnées (GPS, date, appareil) | `FlutterImageCompressImageSanitizerGateway` |
| `og_metadata` | `OgMetadataGateway` | Lire l'aperçu Open Graph d'une page (image, titre, description) | `DioOgMetadataGateway` |
| `public_suffix` | `PublicSuffixGateway` | Reconnaître un suffixe public (`co.uk`, `github.io`) pour refuser les règles trop larges | `PublicSuffixPackagePublicSuffixGateway` |

Quelques cas à connaître :

- **Les gateways sans provider.** `ExchangeTransportGateway` correspond à une connexion : il est créé par
  `BlePeerLinkGateway` à chaque rencontre, et arrive par son flux `connections`. `ExchangeFrameDecoderGateway` garde un
  état propre à une connexion : il est créé par `ExchangeFrameCodecGateway.createDecoder()`.
- **Le registre des hébergeurs.** Plusieurs hébergeurs pourront cohabiter. Un use case ne reçoit donc pas un
  `ImageHostGateway` précis, mais un `ImageHostRegistry` (`image_host.registry.dart`), qui retrouve la bonne
  implémentation à partir du `ImageHostKind` d'un compte. Ajouter un hébergeur, c'est ajouter son implémentation dans
  `imageHostRegistryProvider`. Aujourd'hui, il n'y a qu'Imgur.
- **Pourquoi `MediaHttpGateway` ne suit pas les redirections.** Suivre une redirection, c'est laisser un site de
  confiance envoyer le téléphone n'importe où, et contourner la liste des domaines autorisés. Le gateway remonte la
  redirection, et c'est le use case qui décide.

Les gateways d'échange sont expliqués en détail dans [../exchange/](../exchange/), en particulier
[03-connexion.md](../exchange/03-connexion.md) et [04-session.md](../exchange/04-session.md).
