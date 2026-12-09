# Scope `error_log`

Le journal des erreurs imprévues. Sans serveur, il n'y a pas d'outil de suivi des plantages : ce journal local est le
seul endroit où retrouver une erreur arrivée sur le téléphone d'un utilisateur. Retour au [sommaire](README.md).

Fichiers :
[`error_log.repository.dart`](../../lib/infra/resources/error_log/error_log/error_log.repository.dart),
[`error_log.repository.drift.dart`](../../lib/infra/resources/error_log/error_log/error_log.repository.drift.dart),
[`error_log.mapper.drift.dart`](../../lib/infra/resources/error_log/error_log/error_log.mapper.drift.dart),
[`error_log.config.dart`](../../lib/infra/resources/error_log/error_log/error_log.config.dart).

## Une seule méthode, qui ne lève jamais

```dart
abstract class ErrorLogRepository {
  Future<void> record({required String source, required Object error, required StackTrace stackTrace});
}
```

`ErrorLogRepository` est injecté dans **chaque** use case et chaque service. Il est appelé depuis leur dernier
`catch`, celui des erreurs imprévues (pas les `on DataException` / `on DatasourceException`, qui sont des échecs
prévus). La règle est dans [CLAUDE.md](../../CLAUDE.md), section « Use case rules » ; le schéma complet du traitement
des erreurs est dans [../usecases/](../usecases/).

À cet endroit, plus rien ne peut rattraper une nouvelle erreur. D'où le contrat : **`record` ne lève jamais**. Son
implémentation enveloppe tout dans un `try`, et un échec d'écriture du journal est seulement logué avec `AppLogger`.

```dart
try {
  // construit l'ErrorLog, puis :
  await guardDrift('DriftErrorLogRepository', () async {
    await _database.transaction(() async {
      await _database.into(_database.errorLogs).insert(ErrorLogDriftMapper.toCompanion(errorLog));
      await _keepNewest();
    });
  });
} catch (recordError, recordStackTrace) {
  AppLogger.error('DriftErrorLogRepository', recordError, recordStackTrace);
}
```

L'interface n'a aucune méthode de lecture : personne ne lit le journal dans l'app pour l'instant. Les tests le lisent
directement dans la base.

## Un journal plafonné

L'insertion et l'élagage sont dans la **même transaction** : le journal ne dépasse jamais `maxErrorLogs` (200), même un
instant. Sans plafond, un téléphone qui échoue en boucle remplirait sa base d'erreurs, et la limite de stockage
supprimerait des contenus à leur place.

L'élagage suit le même modèle que le journal des échanges ([05-exchange.md](05-exchange.md)) : une seule suppression
`id NOT IN (les N plus récents)`, triés par `created_at` puis `rowid`. Le `rowid` garantit que la dernière erreur
enregistrée est toujours conservée, même si plusieurs arrivent dans la même milliseconde.

La trace garde la source (nom du use case), le type d'erreur (`runtimeType`), le message et la pile d'appels, sous
forme de texte. Les champs sont dans [../entites/](../entites/).

## Dans les tests

Les tests de use cases injectent souvent `FakeErrorLogRepository`
([`test/helpers/fake_error_log_repository.dart`](../../test/helpers/fake_error_log_repository.dart)), qui retient
seulement les sources reçues. Un test peut ainsi vérifier qu'une erreur imprévue a bien été journalisée, sans base.
Voir [09-tests.md](09-tests.md).
