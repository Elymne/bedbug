# Organisation des fichiers

Ce document te dit où ranger un fichier et comment le nommer. Le but : qu'en lisant un chemin, tu saches ce que fait le
fichier, de quelle couche il est, et quelle technologie il utilise, sans l'ouvrir.

Les règles complètes sont dans [CLAUDE.md](../../CLAUDE.md), section « Architecture ».

## L'arborescence de `lib/`

```text
lib/
  main.dart
  infra/
    resources/     données que l'app garde chez elle, par scope de données
    gateways/      sources extérieures, par source
  logic/
    services/      sous use cases partagés, par scope métier
    usecases/      opérations métier, par scope métier
  application/     tout ce qui dépend de Flutter
  core/            outils techniques sans métier
```

Deux découpages cohabitent, et c'est voulu :

- `infra/` est rangé par **donnée** : tout ce qui touche à un contenu est dans `infra/resources/content/`.
- `logic/` est rangé par **métier** : le fil d'accueil est dans `logic/usecases/feed/`, même s'il lit des contenus, des
  réactions et des signatures.

Pourquoi ? Une même table sert à plusieurs métiers. Si on rangeait les tables par métier, il faudrait choisir à quel
métier appartient la table `contents`, alors que le fil, l'échange, le stockage et la confiance s'en servent tous.

## `infra/resources/` : les données persistées

Un dossier par scope de données, puis un dossier par ressource. Une ressource, c'est une entité ou un value object, avec
tout ce qui sert à la stocker.

```text
infra/resources/
  content/        contenus, réactions, commentaires, dessins, stockage, confiance…
  error_log/      journal des erreurs imprévues
  exchange/       historique des échanges
  image_host/     comptes d'hébergeur d'images et images envoyées
  settings/       réglages de l'utilisateur, marqueur d'installation
  signature/      signatures (le « style » d'un auteur)
  url/            adresse vérifiée (SafeUrl)
```

Exemple réel, la ressource contenu :

```text
infra/resources/content/content/
  content.entity.dart                 Content, la classe mère des contenus
  text_content.entity.dart            un type de contenu (idem link_, media_, drawing_)
  content.entity.detailed.dart        ContentDetailed : contenu + auteur + compteurs, lu par jointure
  content.entity.summary.dart         projection réduite
  content_score.entity.summary.dart   ContentScoreSummary : seulement les colonnes des scores
  content_type.enum.dart              enums de la ressource
  content.extension.dart              getters calculés sur les types de la ressource
  content.config.dart                 constantes publiques (limites, valeurs par défaut)
  content.repository.dart             ContentRepository, l'interface
  content.repository.drift.dart       DriftContentRepository, l'implémentation
  content.mapper.drift.dart           ContentDriftMapper : ligne SQL <-> entité
  content.table.drift                 CREATE TABLE contents, ses index
```

À la racine de `infra/resources/`, on trouve ce qui est commun à toutes les ressources :

| Fichier | Rôle |
| ------------------------- | ------------------------------------------------------------------------------- |
| `drift.database.dart` | `AppDatabase`, son provider, les réglages SQLite et les migrations |
| `drift.converters.dart` | Conversions de colonnes : dates en millisecondes, listes en JSON |
| `drift.guard.dart` | `guardDrift` : transforme toute erreur SQLite en `DatasourceException` |
| `secure_storage.guard.dart` | `guardSecureStorage` : la même chose pour le stockage chiffré |
| `drift.config.dart` | Nom de la base, id des tables à une seule ligne |
| `data.exception.dart` | `DataException` : donnée invalide ou corrompue |
| `datasource.exception.dart` | `DatasourceException` : le stockage lui-même a échoué |

Le détail de chaque repository est dans [../repositories/](../repositories/), celui des entités dans
[../entites/](../entites/).

## `infra/gateways/` : les sources extérieures

Même principe : un dossier par source, puis un dossier par gateway.

```text
infra/gateways/media/photo_picker/
  photo_picker.gateway.dart                 PhotoPickerGateway, l'interface
  photo_picker.gateway.image_picker.dart    ImagePickerPhotoPickerGateway, avec le plugin image_picker
  photo_picker.exception.dart               ses exceptions
```

Les messages qu'un gateway échange (value objects, enums) vivent dans le fichier de son interface. Par exemple
`OgMetadata` est dans `og_metadata.gateway.dart`, et `ExchangeFrame` dans `exchange_frame_codec.gateway.dart`. Ainsi,
qui lit le contrat voit aussi ce qui circule.

La liste complète des gateways est dans [03-interfaces.md](03-interfaces.md).

## `logic/` : use cases et services

Un dossier par opération, rangé dans son scope métier. Chaque dossier a toujours la même forme :

```text
logic/usecases/content/fetch_media/
  fetch_media.usecase.dart    provider + FetchMediaUsecase
  fetch_media.params.dart     FetchMediaParams (absent si NoParams)
  fetch_media.failure.dart    FetchMediaFailure, l'enum des échecs
  fetch_media.result.dart     type de retour propre à ce use case (rare)
  fetch_media.config.dart     constantes publiques (rare)

logic/services/content/delete_contents/
  delete_contents.service.dart
  delete_contents.params.dart
  delete_contents.failure.dart
```

Pourquoi un dossier par use case, même petit ? Parce que chaque use case a au moins trois types (lui, ses paramètres,
ses échecs). Les mettre ensemble dans un dossier évite des fichiers fourre-tout, et rend l'arborescence lisible comme un
catalogue de ce que fait l'app.

Les scopes métier actuels : `comment`, `content`, `exchange`, `feed`, `image_host`, `reaction`, `settings`, `signature`,
`storage`, `trust`. Il y a aujourd'hui deux services : `DeleteContentsService` et `MergeReactionsService`.

Le détail de chaque use case est dans [../usecases/](../usecases/).

## `application/` : Flutter

C'est la seule couche qui importe Flutter. On y trouve :

```text
application/
  app_root.widget.dart     racine de l'app (MaterialApp, thème, langue)
  screens/<écran>/         un dossier par écran
  widgets/<sorte>/         widgets réutilisés par plusieurs écrans (buttons, media, fields…)
  notifiers/               notifiers globaux, watchés par plusieurs widgets
  exchange/                ExchangeSession : le dialogue avec un pair
  drawing/                 rendu des dessins (rasterizer, remplissage)
  router/                  app_router.dart : routes et provider du GoRouter
  style/                   AppColors, AppIcons, AppTextStyles, thème
  validators/              un validator de formulaire par fichier
  formatters/              formateurs de saisie
  l10n/                    fichiers ARB et traductions générées
```

Un écran est découpé en petits widgets, chacun dans son dossier, avec son notifier quand il en a un :

```text
application/screens/home/
  home.screen.dart              HomeScreen : ne fait que placer les widgets
  home.config.dart              constantes de l'écran
  home_feed/
    home_feed.widget.dart       HomeFeed : affiche le fil
    home_feed.notifier.dart     HomeFeedNotifier : son état
  home_nav_bar/ …
```

Pourquoi autant de petits dossiers ? Parce que chaque widget ne watche qu'un seul notifier : quand un état change, seul
le widget qui l'affiche est reconstruit. Le dossier rend ce couple widget / notifier visible. Le détail des écrans est
dans [../vues/](../vues/).

## `core/` : le technique sans métier

```text
core/
  domain/       Usecase, Service, Params, Either, Entity, ValueObject, CursorPage
  extensions/   extensions transverses (DateTime, String, BuildContext…)
  logger/       AppLogger
  config/       AppConfig : lecture de assets/config/<environnement>.json
  notifier/     NotifierState
```

Les classes de `core/domain/` sont présentées dans [02-couches-et-dependances.md](02-couches-et-dependances.md).

## Les suffixes de fichiers

Le nom d'un fichier est en `snake_case`, suivi de suffixes séparés par des points. Le premier dit le **rôle**, le
second la **technologie**.

| Suffixe | Rôle | Exemple réel |
| ------------------------------ | ------------------------------------------ | ------------------------------------------------------ |
| `.entity.dart` | Entité | `reaction.entity.dart` |
| `.entity.detailed.dart` | Entité enrichie par jointure, lecture seule | `content.entity.detailed.dart` |
| `.entity.summary.dart` | Projection réduite, lecture seule | `content_score.entity.summary.dart` |
| `.value_object.dart` | Value object | `trust_settings.value_object.dart` |
| `.enum.dart` | Enum d'une ressource | `content_type.enum.dart` |
| `.extension.dart` | Getters calculés sur une ressource | `signature.extension.dart` |
| `.repository.dart` | Interface de repository | `content.repository.dart` |
| `.repository.<techno>.dart` | Implémentation de repository | `content.repository.drift.dart`, `image_host_account.repository.secure_storage.dart`, `install_marker.repository.shared_preferences.dart` |
| `.mapper.<techno>.dart` | Conversion ligne <-> objet | `content.mapper.drift.dart` |
| `.table.drift` | Schéma SQL | `content.table.drift` |
| `.gateway.dart` | Interface de gateway | `media_http.gateway.dart` |
| `.gateway.<techno>.dart` | Implémentation de gateway | `media_http.gateway.dio.dart`, `peer_link.gateway.ble.dart` |
| `.exception.dart` | Exceptions levées par l'infra | `image_host.exception.dart` |
| `.config.dart` | Constantes publiques du dossier | `storage.config.dart`, `fetch_media.config.dart`, `home.config.dart` |
| `.usecase.dart` | Use case et son provider | `save_content.usecase.dart` |
| `.service.dart` | Service et son provider | `delete_contents.service.dart` |
| `.params.dart` | Paramètres | `save_content.params.dart` |
| `.failure.dart` | Enum des échecs | `save_content.failure.dart` |
| `.result.dart` | Type de retour propre à une opération | `import_exchange_bundle.result.dart` |
| `.screen.dart` | Écran | `create.screen.dart` |
| `.widget.dart` | Widget | `create_publish_button.widget.dart` |
| `.notifier.dart` | Notifier Riverpod et son provider | `create_form.notifier.dart` |
| `.validator.dart` | Validator de formulaire | `safe_url.validator.dart` |

Un exemple qui se lit tout seul : `image_sanitizer.gateway.flutter_image_compress.dart` est l'implémentation, avec le
plugin `flutter_image_compress`, du gateway qui nettoie les photos.

## Où vont les constantes

Une constante publique n'est jamais dans le fichier d'une classe : elle va dans le `.config.dart` du dossier. Ainsi
`maxMediaPerContent` est dans `content.config.dart`, pas dans `content.entity.dart`.

Pourquoi ? Pour qu'on trouve toutes les limites et valeurs par défaut d'un sujet au même endroit, et qu'on puisse les
régler sans fouiller dans la logique. Une constante privée (`_closingTimeout` dans `exchange_session.dart`) reste dans
le fichier qui l'utilise.
