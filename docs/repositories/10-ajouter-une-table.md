# Ajouter une table, ou une migration

La marche à suivre, pas à pas, pour une nouvelle ressource persistée. L'exemple réel est la table `uploaded_images`,
ajoutée en version 2 du schéma. Retour au [sommaire](README.md). Les règles de nommage sont dans
[CLAUDE.md](../../CLAUDE.md), sections « Resources », « Repositories » et « Drift ».

```mermaid
flowchart LR
    A["1. Dossier<br/>de la ressource"] --> B["2. .table.drift"]
    B --> C["3. include<br/>d'AppDatabase"]
    C --> D["4. schemaVersion<br/>+ migration"]
    D --> E["5. build_runner<br/>+ format 120"]
    E --> F["6. Mapper, interface,<br/>implémentation"]
    F --> G["7. Tests"]
```

## 1. Le dossier de la ressource

Une table appartient à une ressource, rangée par **scope de données** :

```text
lib/infra/resources/<scope>/<ressource>/
  <name>.entity.dart              ou <name>.value_object.dart
  <name>.table.drift
  <name>.mapper.drift.dart
  <name>.repository.dart
  <name>.repository.drift.dart
  <ressource>.config.dart         si la ressource a des constantes publiques
```

Avant d'écrire une table, demande-toi si la donnée en a vraiment besoin :

- Une liste lue toujours avec sa ligne, sur laquelle rien ne filtre ? Une colonne JSON suffit.
- Un secret ? Le stockage chiffré, pas la base (voir [08-autres-stockages.md](08-autres-stockages.md)).
- Un réglage unique ? Une table à une ligne, sous `singleRowId` (voir
  [01-base.md](01-base.md#les-tables-à-une-seule-ligne)).

## 2. Le schéma, en SQL

Exemple réel,
[`uploaded_image.table.drift`](../../lib/infra/resources/image_host/uploaded_image/uploaded_image.table.drift) :

```sql
-- Images envoyées par l'utilisateur chez un hébergeur, avec le code qui permet de les y supprimer. Volontairement sans
-- clé étrangère vers les contenus : la ligne doit survivre à la suppression de son contenu.
import '../../drift.converters.dart';

CREATE TABLE uploaded_images (
  id TEXT NOT NULL PRIMARY KEY,
  created_at INTEGER NOT NULL MAPPED BY `const MillisDateTimeConverter()`,
  updated_at INTEGER NOT NULL MAPPED BY `const MillisDateTimeConverter()`,
  kind INTEGER NOT NULL,
  url TEXT NOT NULL,
  delete_handle TEXT NOT NULL,
  content_id TEXT
) AS UploadedImageRow;

CREATE INDEX uploaded_images_content_id ON uploaded_images (content_id);
```

La liste de vérification :

- [ ] Un commentaire en tête qui dit **pourquoi** la table existe, et pourquoi elle a (ou n'a pas) de clé étrangère.
- [ ] Les dates en ``INTEGER ... MAPPED BY `const MillisDateTimeConverter()` ``, jamais en `DATETIME`.
- [ ] Les listes et maps non filtrées en `TEXT` avec `StringListConverter`, `IntListConverter` ou
  `IntStringMapConverter`. Importe `../../drift.converters.dart`.
- [ ] Les enums en `INTEGER`, stockés par leur `value`.
- [ ] Une donnée enfant : `REFERENCES parent (id) ON DELETE CASCADE`, et un `import` du `.table.drift` parent. Une
  donnée qui doit survivre à son parent : pas de clé étrangère, et un commentaire qui le dit.
- [ ] Un gros blob : en **dernière** colonne.
- [ ] Un index pour chaque colonne sur laquelle une requête filtre ou trie.
- [ ] `AS <Name>Row`, et un nom de table qui ne génère pas le nom d'une entité (`<name>_store` si besoin).
- [ ] Pas de trigger : la logique va dans le repository ou le use case.

## 3. L'`include` d'`AppDatabase`

Ajoute le chemin du fichier, dans l'ordre alphabétique, dans
[`drift.database.dart`](../../lib/infra/resources/drift.database.dart) :

```dart
@DriftDatabase(
  include: {
    // ...
    'image_host/uploaded_image/uploaded_image.table.drift',
    // ...
  },
)
```

## 4. La version du schéma et sa migration

Une base existante sur un téléphone ne sera **pas** recréée. Sans migration, ta table n'existerait que sur les
installations neuves. Incrémente `schemaVersion`, puis ajoute une étape à `onUpgrade` :

```dart
@override
int get schemaVersion {
  return 2;
}

// ...
onUpgrade: (migrator, from, to) async {
  if (from < 2) {
    await migrator.createTable(uploadedImages);
    await migrator.createIndex(uploadedImagesContentId);
  }
},
```

- Une étape = un `if (from < N)`, ajouté **après** les précédents. Jamais de `else` : une base très ancienne traverse
  toutes les étapes dans l'ordre.
- N'oublie pas les index : `createTable` ne les crée pas. Leur nom Dart est le nom SQL en camelCase.
- Pour une colonne ajoutée à une table existante, le `Migrator` de drift propose `addColumn`. SQLite exige alors
  qu'une colonne `NOT NULL` ait une valeur par défaut.
- Mets à jour la liste « Étapes » dans la documentation de `migration`, et le tableau des versions de
  [01-base.md](01-base.md#les-versions-du-schéma-et-les-migrations).
- `onCreate` (`createAll`) n'a rien à changer : il crée toujours le schéma le plus récent.

## 5. Générer le code, puis le reformater

```sh
dart run build_runner build --delete-conflicting-outputs
dart format --line-length 120 lib/ test/
```

Le générateur écrit `lib/infra/resources/drift.database.g.dart` : la table, la classe de ligne (`UploadedImageRow`), le
companion (`UploadedImagesCompanion`) et l'accesseur (`_database.uploadedImages`). Il formate à 80 colonnes, d'où le
second passage à 120. Ne modifie jamais le fichier généré à la main.

## 6. Le mapper, l'interface, l'implémentation

**Le mapper** (`<name>.mapper.drift.dart`) : une `abstract final class` avec deux méthodes statiques.

- `toEntity(row)` enveloppe toute la conversion dans un `try`, et relance n'importe quelle erreur en `DataException`.
- `toCompanion(entity)` construit le companion avec `XCompanion.insert(...)`.

**L'interface** (`<name>.repository.dart`) : une `abstract class` avec **seulement** les méthodes dont tes use cases
ont besoin. Pas de `update` ni de `delete` si la donnée n'est jamais modifiée ni supprimée. Documente chaque méthode
par son besoin, pas par sa signature.

**L'implémentation** (`<name>.repository.drift.dart`) :

```dart
/// Nom du repository, repris dans ses exceptions.
const String _source = 'DriftUploadedImageRepository';

/// Provider du [DriftUploadedImageRepository].
final uploadedImageRepositoryProvider = Provider<UploadedImageRepository>((ref) {
  return DriftUploadedImageRepository(ref.read(appDatabaseProvider));
});

class DriftUploadedImageRepository implements UploadedImageRepository {
  DriftUploadedImageRepository(this._database);

  final AppDatabase _database;

  @override
  Future<UploadedImage?> getById(String id) {
    return guardDrift(_source, () async {
      // ...
    });
  }
}
```

Et les règles qui vont avec :

- Chaque méthode publique passe par `guardDrift`.
- Filtres, tris, limites, jointures et agrégats en SQL. Une méthode par lot plutôt qu'un appel par élément.
- Écritures liées dans une transaction (`_database.transaction` ou `_database.batch`).
- Upserts en `insertOnConflictUpdate`, jamais en `REPLACE`.
- Une liste qui défile : `CursorPage<T>` et un curseur opaque, jamais `OFFSET` (voir
  [02-content.md](02-content.md#la-pagination-par-curseur)).
- Une lecture qui a besoin de plusieurs tables : une entité `Detailed` ou `Summary`, construite par jointure (voir
  [../entites/](../entites/)).
- Une méthode qui reçoit une collection vide retourne tout de suite, sans requête (`if (ids.isEmpty) return ...`) :
  une clause `IN ()` vide n'apporte rien.

## 7. Les tests

- Un test du repository sur la base en mémoire, dans `test/integration/` (voir [09-tests.md](09-tests.md)).
- Un test de migration, si tu as touché `schemaVersion` : crée la base actuelle dans un fichier, défais ta migration,
  remets `user_version` à l'ancienne valeur, rouvre (voir [09-tests.md](09-tests.md#tester-une-migration)).

Avant de pousser, rejoue la CI en local :

```sh
dart run tool/ci_check.dart
```

## Et pour modifier une table existante ?

Même chemin, sans l'étape 1 : modifie le `.table.drift`, incrémente `schemaVersion`, ajoute l'étape de migration,
régénère, reformate, adapte le mapper, teste la migration. Toute modification d'un fichier `.table.drift` est un
changement de schéma, même un index.
