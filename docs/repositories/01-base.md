# La base SQLite

Tout ce qui est persisté en SQL passe par une seule base, `AppDatabase`, déclarée dans
[`drift.database.dart`](../../lib/infra/resources/drift.database.dart). Ce document explique comment elle s'ouvre, comment
son schéma évolue, et comment ses erreurs sont contenues. Retour au [sommaire](README.md).

## Les fichiers communs

| Fichier | Rôle |
| ------------------------------------------------------------------------------- | ------------------------------------------------- |
| [`drift.database.dart`](../../lib/infra/resources/drift.database.dart) | `AppDatabase`, son provider, le réglage SQLite, les migrations |
| [`drift.converters.dart`](../../lib/infra/resources/drift.converters.dart) | Convertisseurs de colonnes : dates, listes, maps |
| [`drift.guard.dart`](../../lib/infra/resources/drift.guard.dart) | `guardDrift` : erreurs drift → `DatasourceException` |
| [`drift.config.dart`](../../lib/infra/resources/drift.config.dart) | `databaseName`, `singleRowId` |
| [`data.exception.dart`](../../lib/infra/resources/data.exception.dart) | `DataException` : donnée lue invalide |
| [`datasource.exception.dart`](../../lib/infra/resources/datasource.exception.dart) | `DatasourceException` : le stockage a échoué |
| `drift.database.g.dart` | Généré par `build_runner`, ne jamais l'éditer |

## Ouvrir la base

```dart
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase(
    driftDatabase(
      name: databaseName,
      native: const DriftNativeOptions(setup: configureSqlite),
    ),
  );
  ref.onDispose(database.close);
  return database;
});
```

- `driftDatabase` (paquet `drift_flutter`) ouvre `bedbug.sqlite` dans le dossier documents de l'app, et exécute les
  requêtes dans un **isolate d'arrière-plan**. Une grosse requête ne fige donc pas l'interface.
- La base est ouverte au premier `ref.read(appDatabaseProvider)`, et fermée quand le conteneur de providers est détruit.
- Les tests remplacent ce provider par une base en mémoire (voir [09-tests.md](09-tests.md)).

### Le réglage de SQLite : `configureSqlite`

```dart
void configureSqlite(CommonDatabase database) {
  database.execute('PRAGMA auto_vacuum = INCREMENTAL');
  database.execute('PRAGMA foreign_keys = ON');
}
```

Deux pragmas, appliqués à chaque connexion avant toute requête :

- **`foreign_keys = ON`** : SQLite ignore les clés étrangères par défaut. Sans ce pragma, supprimer un contenu
  laisserait ses réactions orphelines. Toutes les suppressions en cascade du schéma en dépendent.
- **`auto_vacuum = INCREMENTAL`** : sans lui, un fichier SQLite ne rétrécit jamais, même après avoir supprimé la moitié
  des données. Or le poids réel de la base **est** la mesure de la limite de stockage (voir plus bas). Ce pragma doit
  être posé avant la création de la première table : c'est pour ça qu'il est dans le `setup`, pas dans une migration.

C'est une fonction de premier niveau, pas une méthode : drift doit pouvoir l'envoyer à l'isolate de la base.

### Mesurer et libérer la place

`AppDatabase` ajoute deux méthodes à ce que drift génère. Seul `DriftStorageRepository` les appelle.

| Méthode | SQL | Pourquoi |
| -------------------- | --------------------------------------------------------- | ------------------------------------------- |
| `usedSizeInBytes()` | `(page_count - freelist_count) * page_size` | Poids réel, sans les pages libérées |
| `releaseFreePages()` | `PRAGMA incremental_vacuum` | Rend au système les pages libres |

Pourquoi mesurer le fichier plutôt qu'additionner le poids des contenus ? Parce que la somme oublierait les réactions,
les signatures, les index et les journaux. Et une valeur calculée ne peut pas dériver après un crash ou une écriture
oubliée : elle est relue sur le disque à chaque fois.

## Le schéma : des tables déclarées en SQL

Les tables ne sont pas des classes Dart. Chaque ressource déclare la sienne en SQL, dans un fichier
`<name>.table.drift`, et `AppDatabase` les liste toutes dans son `include` :

```dart
@DriftDatabase(
  include: {
    'content/comment/comment.table.drift',
    'content/content/content.table.drift',
    // ... une ligne par table
    'signature/signature/signature.table.drift',
  },
)
class AppDatabase extends _$AppDatabase { ... }
```

Pourquoi du SQL ? Le schéma se lit d'un coup d'œil, avec ses index et ses clés étrangères. Et les classes `Table` de
drift imposent des getters en `=>`, interdits par le style du projet ([CLAUDE.md](../../CLAUDE.md), section « Drift »).

Chaque table nomme sa classe de ligne avec `AS <Name>Row` (`ContentRow`, `SignatureRow`), et ne doit pas générer une
classe qui porte le nom d'une entité. C'est pour ça que les réglages vivent dans `user_settings_store` et
`trust_settings_store` : `user_settings` aurait généré une classe `UserSettings`, en conflit avec le value object.

### Le schéma réel

```mermaid
erDiagram
    contents {
        TEXT id PK
        INTEGER created_at "ms, date de l'auteur"
        INTEGER stored_at "ms, date de réception ici"
        TEXT signature_id "sans FK"
        INTEGER type "texte, lien, média, dessin"
        INTEGER origin
        TEXT search_title "titre en minuscules"
        TEXT flair
        INTEGER size_in_bytes
        REAL broadcast_score
        REAL survival_score
        REAL display_score
        TEXT tag_values "JSON"
        TEXT media_urls "JSON"
        TEXT media_kinds "JSON"
        BLOB drawing_data "dernière colonne"
    }
    reactions {
        TEXT id PK
        TEXT content_id FK "ON DELETE CASCADE"
        TEXT author_id
        INTEGER updated_at "ms"
        TEXT avatar_frames "JSON"
    }
    comments {
        TEXT id PK
        TEXT content_id FK "ON DELETE CASCADE"
        TEXT signature_id
        INTEGER created_at "ms"
        TEXT body
    }
    viewed_contents {
        TEXT id PK, FK "= contents.id, ON DELETE CASCADE"
        INTEGER created_at "ms, date de la première vue"
    }
    seen_contents {
        TEXT id PK "id d'un contenu, sans FK"
        INTEGER created_at "ms, départ de la rétention"
    }
    uploaded_images {
        TEXT id PK
        INTEGER created_at "ms, date de l'envoi"
        INTEGER kind
        TEXT url
        TEXT delete_handle "secret"
        TEXT content_id "nullable, sans FK"
    }
    signatures {
        TEXT id PK "'local' pour la signature locale"
        TEXT pseudo
        TEXT avatar_frames "JSON"
        TEXT social_links "JSON"
    }
    exchange_logs {
        TEXT id PK
        INTEGER created_at "ms"
        INTEGER outcome
        INTEGER duration_in_millis
    }
    error_logs {
        TEXT id PK
        INTEGER created_at "ms"
        TEXT source
        TEXT stack_trace
    }
    storage_settings {
        INTEGER id PK "toujours 0"
        INTEGER max_size_in_bytes
        INTEGER strategy
    }
    trust_settings_store {
        INTEGER id PK "toujours 0"
        TEXT media_trusted_patterns "JSON"
        TEXT link_trusted_patterns "JSON"
    }
    user_settings_store {
        INTEGER id PK "toujours 0"
        TEXT blocked_urls "JSON"
        BOOLEAN is_exchange_enabled
    }
    drawing_drafts {
        INTEGER id PK "toujours 0"
        BLOB data
    }

    contents ||--o{ reactions : "content_id, CASCADE"
    contents ||--o{ comments : "content_id, CASCADE"
    contents ||--o| viewed_contents : "id, CASCADE"
    contents |o..o{ seen_contents : "même id, sans FK"
    contents |o..o{ uploaded_images : "content_id, sans FK"
    signatures |o..o{ contents : "signature_id, sans FK"
```

Les traits pleins sont de vraies clés étrangères. Les pointillés sont des liens logiques, volontairement sans
contrainte. Seules les colonnes utiles à la compréhension sont listées : le détail des champs est dans
[../entites/](../entites/).

### Les index

| Index | Colonnes | Requête servie |
| --------------------------- | ---------------------------------- | ------------------------------------------------- |
| `contents_display_score` | `display_score DESC, id` | Fil, recherche, pages par flair ou signature |
| `contents_broadcast_score` | `broadcast_score DESC` | Contenus prioritaires de l'offre d'échange |
| `contents_survival_score` | `survival_score, created_at` | Contenus à supprimer en premier (limite de stockage) |
| `contents_flair` | `flair` | Page d'un flair, suggestions de flair |
| `contents_signature_id` | `signature_id` | Contenus d'une signature |
| `contents_origin` | `origin, created_at DESC` | « Mes contenus », exclusion des contenus possédés |
| `reactions_content_id` | `content_id, updated_at` | Réactions d'un contenu, nombre, dernière réaction |
| `comments_content_id` | `content_id` | Commentaires d'un contenu |
| `seen_contents_created_at` | `created_at` | Purge des traces de plus de 30 jours |
| `uploaded_images_content_id` | `content_id` | Recherche des envois orphelins |
| `signatures_pseudo` | `pseudo COLLATE NOCASE` | Suggestions de pseudo, insensibles à la casse |
| `exchange_logs_created_at` | `created_at DESC` | Journal des échanges, du plus récent au plus ancien |
| `error_logs_created_at` | `created_at` | Élagage du journal des erreurs |

L'index `contents_display_score` finit par `id` parce que la pagination trie par score **puis** par identifiant (voir
[02-content.md](02-content.md#la-pagination-par-curseur)).

### Les choix du schéma

**Une seule table pour tous les contenus.** Texte, lien, média et dessin partagent `contents`, distingués par `type`.
Les colonnes propres à un type restent nulles pour les autres. Le fil mélange tous les types, trié par un seul score :
une table par type obligerait à faire une union à chaque page.

**Les dates en millisecondes.** Drift stocke les `DateTime` en secondes par défaut. Or l'échange compare des dates de
réaction à la milliseconde près. Toutes les colonnes de date utilisent donc `MillisDateTimeConverter` :

```sql
created_at INTEGER NOT NULL MAPPED BY `const MillisDateTimeConverter()`,
```

Un entier se compare et se trie aussi directement en SQL (`stored_at <= ?`, `ORDER BY created_at`).

**Les listes en JSON.** Les frames d'un bedbug, les adresses des médias, les tags, les motifs de confiance sont stockés
en texte JSON. Aucune requête ne filtre dessus, et ils sont toujours lus avec leur ligne : une table enfant
coûterait une jointure à chaque lecture pour rien. Seule exception filtrée : `getReceivedUrlSummaries` compare
`media_urls` à `'[]'`, une égalité simple sur le texte.

**Le blob en dernier.** `drawing_data` est la dernière colonne de `contents`. SQLite range les grosses valeurs dans des
pages de débordement, et ne les lit que si la requête demande la colonne. Une requête qui ne lit que les scores ne
touche donc jamais au dessin. C'est pour ça que les lectures de scores et de résumés utilisent `selectOnly`, avec
une liste de colonnes.

**`seen_contents` sans clé étrangère.** Cette table retient les contenus déjà reçus ou supprimés, pour qu'un pair ne
les fasse pas retélécharger. Elle doit **survivre** à la suppression du contenu : une clé étrangère en cascade
l'effacerait au pire moment.

**`uploaded_images` sans clé étrangère.** Même raisonnement : quand un contenu est supprimé, la ligne de son image doit
rester, pour que l'image soit ensuite supprimée chez l'hébergeur. Un envoi dont le contenu a disparu est justement ce
que `getOrphans` cherche.

**`contents.signature_id` sans clé étrangère.** Un contenu peut être anonyme (`anonymous`, une signature jamais
stockée), ou signé `local` avant que l'utilisateur ait configuré sa signature. La signature est jointe à gauche à la
lecture, et peut manquer.

**`viewed_contents` en cascade.** À l'inverse de `seen_contents`, la trace d'affichage n'a de sens que tant que le
contenu existe. Son `id` est à la fois clé primaire et clé étrangère : au plus une trace par contenu.

**Pas de triggers.** Le schéma ne contient aucune logique cachée : les règles (plafonds, rétention, élagage) sont
écrites dans les repositories et les use cases, là où on les lit.

## Les tables à une seule ligne

Quatre tables ne gardent qu'une ligne, d'identifiant `singleRowId` (`0`, dans `drift.config.dart`) :

| Table | Repository | Contenu |
| ---------------------- | ------------------------- | -------------------------------------- |
| `storage_settings` | `StorageRepository` | Limite de stockage et stratégie |
| `trust_settings_store` | `TrustSettingsRepository` | Domaines de confiance et zones grises |
| `user_settings_store` | `UserSettingsRepository` | Blocages, anonymat, échange activé |
| `drawing_drafts` | `DrawingDraftRepository` | Brouillon de l'éditeur de dessin |

Elles suivent toutes le même modèle :

- `get()` lit la ligne `0` et retourne `null` si elle n'existe pas encore. C'est le use case qui choisit la valeur par
  défaut (`defaultStorage`, `defaultTrustSettings`, `defaultUserSettings`), pas le repository.
- `save()` écrit avec `insertOnConflictUpdate` : la ligne est créée la première fois, mise à jour ensuite.
- `clear()`, quand il existe, supprime la ligne pour revenir au défaut.

Pourquoi une table et pas `shared_preferences` ? Ces réglages sont lus par des use cases et peuvent contenir des listes.
Une table les met dans la même base, le même test en mémoire et les mêmes garanties d'écriture que le reste.

## Les convertisseurs : `drift.converters.dart`

| Convertisseur | Dart | SQL | Utilisé pour |
| ------------------------ | ------------------ | --------------------- | -------------------------------------------- |
| `MillisDateTimeConverter` | `DateTime` | `INTEGER` (ms) | Toutes les dates |
| `StringListConverter` | `List<String>` | `TEXT` JSON | Frames d'avatar, URL de médias, motifs, blocages |
| `IntListConverter` | `List<int>` | `TEXT` JSON | Tags, genres de médias (codes d'enum) |
| `IntStringMapConverter` | `Map<int, String>` | `TEXT` JSON | Liens sociaux d'une signature |

`IntStringMapConverter` écrit les clés en texte, puis les relit en entiers : JSON n'accepte que des clés textuelles.

Les enums sont stockés par leur `value` entière, jamais par leur nom ni leur index. On peut ainsi renommer ou réordonner
un enum sans casser les données. Le mapper relit la valeur avec `firstWhere`, et une valeur inconnue devient une
`DataException`.

## Contenir les erreurs : `guardDrift`

Une erreur drift ou SQLite peut prendre beaucoup de formes : `SqliteException`, `DriftRemoteException` (la base tourne
dans un isolate), `DriftWrappedException`, `CouldNotRollBackException`. Les use cases ne doivent en connaître que deux.

```dart
Future<T> guardDrift<T>(String source, Future<T> Function() action) async {
  try {
    return await action();
  } on DataException {
    rethrow;
  } on DatasourceException {
    rethrow;
  } on Exception catch (error) {
    throw DatasourceException(source, error);
  }
}
```

Chaque méthode publique d'un repository drift enveloppe son corps dans `guardDrift(_source, ...)`, où `_source` est le
nom de la classe. Résultat :

| Exception | Signifie | Levée par |
| --------------------- | ---------------------------------------------------- | -------------------------------------------- |
| `DataException` | La donnée lue est invalide : enum inconnu, curseur modifié, blob illisible | Les mappers, les décodages de curseur |
| `DatasourceException` | Le stockage a échoué : base fermée, disque plein, contrainte violée | `guardDrift`, à partir de n'importe quelle `Exception` |

Les `Error` Dart (`StateError` d'un `firstWhere` sans résultat, `TypeError` d'un `!` sur une colonne nulle) ne sont pas
des `Exception` : `guardDrift` ne les verrait pas. Les mappers enveloppent donc eux-mêmes leur conversion dans un `try`
et lèvent une `DataException`.

Le use case attrape ensuite ces deux exceptions et les traduit en failure typée. Tout le reste tombe dans son dernier
`catch`, qui l'écrit dans le journal des erreurs (voir [06-error-log.md](06-error-log.md)).

Les repositories qui ne sont pas sur drift ont leur équivalent : `guardSecureStorage`
([`secure_storage.guard.dart`](../../lib/infra/resources/secure_storage.guard.dart)) pour le stockage chiffré, et un
`try` explicite pour `shared_preferences` (voir [08-autres-stockages.md](08-autres-stockages.md)).

## Les versions du schéma et les migrations

```dart
@override
int get schemaVersion {
  return 2;
}

@override
MigrationStrategy get migration {
  return MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
    },
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await migrator.createTable(uploadedImages);
        await migrator.createIndex(uploadedImagesContentId);
      }
    },
  );
}
```

| Version | Changement |
| ------- | ---------------------------------------------------------------------------------- |
| 1 | Schéma initial : toutes les tables sauf `uploaded_images`, créées par `createAll` |
| 2 | Table `uploaded_images` et son index `uploaded_images_content_id` (images envoyées chez un hébergeur) |

- Un téléphone neuf passe par `onCreate` : `createAll` crée directement le schéma le plus récent.
- Un téléphone qui a une base plus ancienne passe par `onUpgrade`. Chaque étape est un `if (from < N)`, jamais un
  `else` : une base en version 1 qui saute à la version 4 doit traverser les étapes 2, 3 et 4 dans l'ordre.
- SQLite garde la version dans `PRAGMA user_version`. Le test de migration s'en sert (voir [09-tests.md](09-tests.md)).

Pour ajouter une étape, suis [10-ajouter-une-table.md](10-ajouter-une-table.md).
