# Tester un repository

Les repositories drift sont testés sur une **vraie** base SQLite, en mémoire. Pas de mock de la base : ce qu'on veut
vérifier, ce sont justement les requêtes, les jointures, les cascades et les transactions. Retour au
[sommaire](README.md).

## La base en mémoire

Tout tient dans [`test/helpers/drift_test_helper.dart`](../../test/helpers/drift_test_helper.dart) :

```dart
Override testDatabaseOverride() {
  return appDatabaseProvider.overrideWith((ref) {
    final database = AppDatabase(NativeDatabase.memory(setup: configureSqlite));
    ref.onDispose(database.close);
    return database;
  });
}

ProviderContainer createTestContainer({List<Override> overrides = const []}) {
  return ProviderContainer(overrides: [testDatabaseOverride(), ...overrides]);
}
```

Ce qu'il faut en retenir :

- **Une base neuve par conteneur.** Chaque test part d'une base vide, créée par `onCreate` avec le schéma le plus
  récent. Aucun état ne fuit d'un test à l'autre.
- **Le même `configureSqlite` qu'en production.** Les clés étrangères et l'`auto_vacuum` sont actifs : une cascade
  oubliée ou une réaction sans contenu échouent en test comme sur le téléphone.
- **La base est fermée avec le conteneur.** Appelle `container.dispose()` dans `tearDown`, sinon drift signale
  plusieurs bases ouvertes d'un test à l'autre.
- **Le reste de l'app ne change pas.** Les providers des repositories lisent `appDatabaseProvider` : ils reçoivent la
  base en mémoire sans rien savoir.

## Où sont les tests

| Dossier | Ce qu'on y teste | Exemples |
| ------------------- | ------------------------------------------------------------ | ------------------------------------------- |
| `test/integration/` | Repositories et use cases sur la base en mémoire | `app_database_test.dart`, `uploaded_image_repository_test.dart`, `error_log_repository_test.dart` |
| `test/unit/` | Repositories hors base, avec un faux stockage | `image_host_account_repository_test.dart` |

La plupart des comportements de repository sont testés **à travers les use cases** (`content_usecases_test.dart`,
`home_feed_viewed_contents_test.dart`, `recalculate_scores_writes_test.dart`…) : c'est le contrat qui compte, pas la
requête. Un test de repository dédié se justifie pour une règle propre au stockage : cascade, migration, plafond,
requête de jointure.

## Écrire un test de repository drift

Le modèle, tiré de [`uploaded_image_repository_test.dart`](../../test/integration/uploaded_image_repository_test.dart) :

```dart
void main() {
  late ProviderContainer container;
  late AppDatabase database;
  late DriftUploadedImageRepository repository;

  setUp(() {
    container = createTestContainer();
    database = container.read(appDatabaseProvider);
    repository = DriftUploadedImageRepository(database);
  });

  tearDown(() {
    container.dispose();
  });

  test('un envoi dont le contenu a été supprimé est orphelin, quelle que soit sa date', () async {
    await _insertContent(database, 'content-1');
    await repository.save(_image('image-1', now));
    await repository.attachToContent(['image-1'], 'content-1', now);

    await (database.delete(database.contents)..where((table) => table.id.equals('content-1'))).go();

    final orphans = await repository.getOrphans(abandonedBefore);
    expect(orphans.map((image) => image.id), ['image-1']);
  });
}
```

Les étapes :

1. **Monte le conteneur** avec `createTestContainer()`, et lis la base avec `container.read(appDatabaseProvider)`.
2. **Instancie le repository** directement sur cette base (`DriftXRepository(database)`), ou lis son provider.
3. **Prépare l'état de départ en écrivant dans la base**, avec les companions générés (`ContentsCompanion.insert`).
   N'ajoute pas au repository une méthode que seuls les tests utiliseraient.
4. **Appelle la méthode testée**, puis vérifie le résultat, ou relis la base directement quand le repository n'a pas de
   méthode de lecture (comme `ErrorLogRepository`).
5. **Ferme** avec `container.dispose()`.

Pour les dates, choisis des valeurs fixes (`DateTime(2026, 11, 27, 12)`), jamais `DateTime.now()` dans une assertion.

### Les aides partagées

| Aide | Fichier | Rôle |
| -------------------------------------------- | ----------------------------------- | ------------------------------------------------ |
| `createTestContainer`, `testDatabaseOverride` | `drift_test_helper.dart` | Base en mémoire |
| `addTestContents` | `content_test_helper.dart` | Crée des contenus texte minimaux, pour y rattacher réactions ou commentaires (clé étrangère) |
| `insertTestContents`, `insertTestReactions` | `content_test_helper.dart` | Écrit un état de départ précis, en un lot, sans passer par les règles des use cases |
| `readTestContents`, `readTestViewedIds` | `content_test_helper.dart` | Relit la base directement |
| `FakeErrorLogRepository` | `fake_error_log_repository.dart` | Retient les sources des erreurs journalisées |

## Ce que teste déjà `app_database_test.dart`

[`app_database_test.dart`](../../test/integration/app_database_test.dart) vérifie les garanties de la base elle-même,
indépendamment des repositories :

- les dates gardent leurs millisecondes (`MillisDateTimeConverter`) ;
- supprimer un contenu supprime ses réactions et sa trace d'affichage, **pas** sa trace de réception
  (`seen_contents`) ;
- une réaction sans contenu est refusée (clé étrangère active) ;
- le poids utilisé grandit avec les données et rebaisse après `releaseFreePages`.

Si tu changes `configureSqlite`, une clé étrangère ou un convertisseur, c'est ce fichier qui doit casser en premier.

## Tester une migration

Une base en mémoire part toujours du schéma le plus récent : elle ne passe jamais par `onUpgrade`. Pour tester une
migration, il faut un **fichier**, qu'on ramène à l'ancienne version, puis qu'on rouvre. Exemple réel, dans
`uploaded_image_repository_test.dart` :

```dart
final directory = await Directory.systemTemp.createTemp('bedbug_migration');
addTearDown(() => directory.delete(recursive: true));
final file = File('${directory.path}/app.sqlite');

// Base de la version 1 : le schéma actuel, sans la table ajoutée en version 2.
final oldDatabase = AppDatabase(NativeDatabase(file, setup: configureSqlite));
await oldDatabase.customStatement('DROP TABLE uploaded_images');
await oldDatabase.customStatement('PRAGMA user_version = 1');
await oldDatabase.close();

final migrated = AppDatabase(NativeDatabase(file, setup: configureSqlite));
addTearDown(migrated.close);
await DriftUploadedImageRepository(migrated).save(_image('image-1', now));

final version = await migrated.customSelect('PRAGMA user_version').getSingle();
expect(version.read<int>('user_version'), 2);
```

Le principe : crée la base actuelle, défais à la main ce que la migration ajoute, remets `user_version` à l'ancienne
valeur, ferme. À la réouverture, drift voit une version plus ancienne et joue `onUpgrade`. Le test vérifie ensuite la
version et le fonctionnement du repository.

## Tester un repository hors base

Pour le stockage chiffré, `flutter_secure_storage` fournit un faux en mémoire
([`image_host_account_repository_test.dart`](../../test/unit/image_host_account_repository_test.dart)) :

```dart
setUp(() {
  FlutterSecureStorage.setMockInitialValues({});
  repository = SecureStorageImageHostAccountRepository(const FlutterSecureStorage());
});
```

On peut aussi y poser une valeur corrompue pour vérifier la `DataException` :

```dart
FlutterSecureStorage.setMockInitialValues({'image_host_account.0': 'pas du json'});
expect(repository.get(ImageHostKind.imgur), throwsA(isA<DataException>()));
```

## Lancer les tests

```sh
flutter test                                              # tout
flutter test test/integration                             # les tests sur base en mémoire
flutter test test/integration/app_database_test.dart      # un seul fichier
```
