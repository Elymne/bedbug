# Scope `exchange`

Ce que le téléphone garde de ses échanges avec les pairs. Les contenus échangés, eux, sont dans le scope `content`
([02-content.md](02-content.md)). Le déroulé d'un échange est raconté dans [../exchange/](../exchange/). Retour au
[sommaire](README.md).

| Repository | Stockage | Rôle |
| ----------------------- | ----------------------- | ------------------------------------------------- |
| `ExchangeLogRepository` | drift, table `exchange_logs` | Journal des échanges, pour comprendre un échec |
| `KeychainRepository` | aucun | Interface vide, réservée aux contenus chiffrés |

## `ExchangeLogRepository`

Fichiers :
[`exchange_log.repository.dart`](../../lib/infra/resources/exchange/exchange_log/exchange_log.repository.dart),
[`exchange_log.repository.drift.dart`](../../lib/infra/resources/exchange/exchange_log/exchange_log.repository.drift.dart),
[`exchange_log.mapper.drift.dart`](../../lib/infra/resources/exchange/exchange_log/exchange_log.mapper.drift.dart).

Chaque tentative d'échange laisse une trace : le pair, l'issue, la durée, l'étape attendue en cas d'échec, les octets
envoyés et reçus, et le nombre de contenus et de réactions importés, refusés ou supprimés. Les champs sont détaillés
dans [../entites/](../entites/).

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ------------------- | ---------------------------------------------------------- | ---------------------------- |
| `addOne` | Enregistre une trace (upsert sur son identifiant) | `SaveExchangeLogUsecase` |
| `keepNewest` | Ne garde que les N traces les plus récentes | `SaveExchangeLogUsecase` |
| `getAllNewestFirst` | Toutes les traces, de la plus récente à la plus ancienne | `GetExchangeLogsUsecase` |

`SaveExchangeLogUsecase` appelle `addOne` puis `keepNewest(maxExchangeLogs)`, avec `maxExchangeLogs` = 300
([`save_exchange_log.config.dart`](../../lib/logic/usecases/exchange/save_exchange_log/save_exchange_log.config.dart)).
Le journal ne grossit donc jamais au-delà, même sur un téléphone qui croise des pairs toute la journée.

**L'élagage en une requête.** `keepNewest` ne relit pas les traces : il supprime tout ce qui n'est pas dans la
sous-requête des N plus récentes.

```dart
final newestIds = _database.selectOnly(table)
  ..addColumns([table.id])
  ..orderBy([
    OrderingTerm(expression: table.createdAt, mode: OrderingMode.desc),
    OrderingTerm(expression: table.rowId, mode: OrderingMode.desc),
  ])
  ..limit(limit);
await (_database.delete(table)..where((row) => row.id.isNotInQuery(newestIds))).go();
```

Le `rowid` départage deux traces de même date : la dernière enregistrée passe en premier. `getAllNewestFirst` utilise
exactement le même ordre, donc les traces conservées sont exactement les premières de la liste affichée.

**Le mapper.** L'issue (`outcome`) et l'étape attendue (`awaited_step`) sont stockées par la `value` de leur enum. Une
valeur inconnue lève une `DataException`. La durée est stockée en millisecondes (`duration_in_millis`) et relue en
`Duration`.

## `KeychainRepository`

Fichier : [`keychain.repository.dart`](../../lib/infra/resources/exchange/keychain/keychain.repository.dart).

L'entité `Keychain` (un portefeuille de clés privées pour déchiffrer les contenus d'un sub) existe, mais aucun use case
ne s'en sert encore. Son repository est donc une `abstract class` **vide**, sans implémentation, sans table et sans
provider. Il sera complété avec les méthodes réellement nécessaires quand un premier use case en aura besoin : c'est la
règle « pas de CRUD imposé » poussée au bout (voir le [README](README.md#pourquoi-des-interfaces-sans-crud-imposé)).
