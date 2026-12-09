# Repositories et persistance

Cette partie explique où et comment BedBug garde ses données sur le téléphone. Il n'y a pas de serveur : tout ce que
l'app sait (contenus reçus, réactions, réglages, journaux) vit dans une base SQLite locale, plus deux petits stockages
annexes. Lis cette page d'abord, puis le document du scope qui t'intéresse.

| Sujet | Question | Document |
| ------------------- | ------------------------------------------------------------------ | -------------------------------------------------- |
| La base | Comment la base est-elle ouverte, migrée, protégée des erreurs ? | [01-base.md](01-base.md) |
| Scope `content` | Contenus, réactions, commentaires, traces, stockage, confiance ? | [02-content.md](02-content.md) |
| Scope `signature` | Comment sont gardées la signature locale et celles des pairs ? | [03-signature.md](03-signature.md) |
| Scope `settings` | Où sont les réglages et la marque d'installation ? | [04-settings.md](04-settings.md) |
| Scope `exchange` | Que garde-t-on des échanges avec les pairs ? | [05-exchange.md](05-exchange.md) |
| Scope `error_log` | Où finissent les erreurs imprévues ? | [06-error-log.md](06-error-log.md) |
| Scope `image_host` | Comment sont gardés les comptes d'hébergeur et les images envoyées ? | [07-image-host.md](07-image-host.md) |
| Autres stockages | Qu'est-ce qui n'est pas dans SQLite, et pourquoi ? | [08-autres-stockages.md](08-autres-stockages.md) |
| Tests | Comment tester un repository sur une vraie base ? | [09-tests.md](09-tests.md) |
| Ajouter une table | Quelles étapes pour une nouvelle table ou une migration ? | [10-ajouter-une-table.md](10-ajouter-une-table.md) |

Les règles de rangement (un dossier par ressource, suffixes de fichiers) sont dans [CLAUDE.md](../../CLAUDE.md), section
« Resources » et « Repositories ». Les champs des entités sont décrits dans [../entites/](../entites/). Ceux qui
appellent les repositories, les use cases et les services, sont dans [../usecases/](../usecases/).

## Le rôle d'un repository

Un repository est la seule porte d'entrée vers une donnée persistée. Un use case ne voit jamais une table, une ligne ou
une requête : il appelle une méthode qui parle son langage (`getHomeFeedPage`, `deleteManyAsSeen`) et reçoit des
entités.

Concrètement, un repository c'est trois choses :

1. **Une interface** (`<name>.repository.dart`) : une `abstract class` qui dit ce qu'on peut faire de la donnée.
2. **Une implémentation** (`<name>.repository.drift.dart`, `.secure_storage.dart`, `.shared_preferences.dart`) : le code
   qui parle vraiment au stockage. Le suffixe dit la technologie.
3. **Un provider Riverpod**, déclaré juste avant l'implémentation, qui renvoie l'interface :

```dart
final contentRepositoryProvider = Provider<ContentRepository>((ref) {
  return DriftContentRepository(ref.read(appDatabaseProvider));
});
```

Le use case reçoit le repository par ce provider. Il dépend donc du type `ContentRepository`, jamais de
`DriftContentRepository`.

## Pourquoi des interfaces sans CRUD imposé

Il n'y a pas de classe de base `Repository<T>` avec `getAll`, `getById`, `update`, `delete`. Chaque interface déclare
seulement les méthodes dont ses use cases ont besoin, avec un nom qui dit le besoin.

Pourquoi ce choix :

- **Une méthode qui n'existe pas ne peut pas être mal utilisée.** Une réaction n'a pas de `update` : on la remplace.
  Un commentaire n'est jamais modifié : il n'a ni `update` ni `delete`. Le contrat raconte la vie de la donnée.
- **Le travail lourd reste en SQL.** Un CRUD générique pousse à tout charger puis filtrer en Dart. Ici, une méthode
  comme `getReceivedSummariesBySurvival(limit)` trie et limite dans SQLite, et ne lit que les colonnes utiles.
- **Les écritures liées sont atomiques.** `deleteManyAsSeen` supprime des contenus et les note comme vus dans la même
  transaction. Avec un CRUD, le use case enchaînerait deux appels, et une coupure entre les deux laisserait la base
  incohérente.
- **L'interface sert à substituer, pas à imposer une forme.** Elle permet un faux dans les tests
  (`FakeErrorLogRepository`) et un changement de stockage sans toucher aux use cases.

Exemple extrême : `KeychainRepository` (`exchange/keychain/`) est une interface **vide**. Aucun use case ne l'utilise
encore, donc elle ne déclare rien, et n'a pas d'implémentation.

## Du use case au fichier SQLite

```mermaid
flowchart TD
    UC["Use case / service<br/>(lib/logic)"] -->|"ref.read(contentRepositoryProvider)"| IF["ContentRepository<br/>interface"]
    IF -.->|implémentée par| IMPL["DriftContentRepository<br/>content.repository.drift.dart"]
    IMPL -->|"guardDrift(...)"| MAP["ContentDriftMapper<br/>ligne ↔ entité"]
    IMPL --> DB["AppDatabase<br/>drift.database.dart"]
    DB -->|"code généré<br/>drift.database.g.dart"| TABLES["Tables déclarées en SQL<br/>*.table.drift"]
    DB -->|"driftDatabase(), isolate d'arrière-plan"| SQLITE[("bedbug.sqlite<br/>dossier documents de l'app")]
```

À retenir :

- Toutes les implémentations drift partagent **une seule** `AppDatabase`, fournie par `appDatabaseProvider`.
- Chaque méthode passe par `guardDrift` : seules `DataException` et `DatasourceException` sortent d'un repository. Les
  use cases les attrapent et les traduisent en `Either` (voir [../usecases/](../usecases/)).
- Le mapper est un fichier à part (`<name>.mapper.drift.dart`). Il est réutilisé par les autres repositories qui lisent
  la même table par jointure : `DriftContentRepository` appelle `SignatureDriftMapper` pour construire un
  `ContentDetailed`.

## Les repositories en un coup d'œil

| Scope | Repository | Stockage | Table(s) |
| ------------ | ---------------------------- | ------------------------ | --------------------------------- |
| `content` | `ContentRepository` | drift | `contents` (+ `seen_contents`) |
| `content` | `ReactionRepository` | drift | `reactions` |
| `content` | `CommentRepository` | drift | `comments` |
| `content` | `SeenContentRepository` | drift | `seen_contents` |
| `content` | `ViewedContentRepository` | drift | `viewed_contents` |
| `content` | `StorageRepository` | drift | `storage_settings` + pragmas |
| `content` | `TrustSettingsRepository` | drift | `trust_settings_store` |
| `content` | `DrawingDraftRepository` | drift | `drawing_drafts` |
| `signature` | `SignatureRepository` | drift | `signatures` |
| `settings` | `UserSettingsRepository` | drift | `user_settings_store` |
| `settings` | `InstallMarkerRepository` | shared_preferences | clé `install_marker` |
| `exchange` | `ExchangeLogRepository` | drift | `exchange_logs` |
| `exchange` | `KeychainRepository` | aucun (interface vide) | — |
| `error_log` | `ErrorLogRepository` | drift | `error_logs` |
| `image_host` | `UploadedImageRepository` | drift | `uploaded_images` |
| `image_host` | `ImageHostAccountRepository` | flutter_secure_storage | clés `image_host_account.<kind>` |

## Où est le code

```text
lib/infra/resources/                  la base, ses convertisseurs, ses gardes, ses exceptions
lib/infra/resources/<scope>/<res>/    une ressource : table, mapper, interface, implémentation, constantes
lib/infra/resources/drift.database.g.dart   généré par build_runner, ne jamais l'éditer
lib/core/domain/cursor_page.dart      la page des listes paginées
test/helpers/drift_test_helper.dart   la base en mémoire des tests
```
