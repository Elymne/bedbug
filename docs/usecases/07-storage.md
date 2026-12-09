# Scope `storage` : ne jamais remplir le téléphone

Les échanges passifs ajoutent des contenus sans que l'utilisateur intervienne. Sans limite, ils finiraient par remplir
le téléphone. Ce scope fixe une limite de poids, classe les contenus par « valeur de survie », et supprime les moins
précieux quand la limite est dépassée. Le value object `Storage` et ses constantes sont décrits dans
[`../entites/`](../entites/).

Dossier : [`lib/logic/usecases/storage/`](../../lib/logic/usecases/storage/).

| Use case | En une ligne | Appelé par |
| --------------------------------- | ------------------------------------------------------- | ------------------------------------------------- |
| `GetStorageUsecase` | Lire la limite, en créant la configuration par défaut | `StorageSectionNotifier` |
| `SaveStorageLimitUsecase` | Changer la limite, dans ses bornes | `StorageSectionNotifier` |
| `RecalculateSurvivalScoresUsecase` | Faire vieillir le score de survie | `PassiveExchangeNotifier`, `StorageSectionNotifier` |
| `EnforceStorageLimitUsecase` | Supprimer des contenus reçus jusqu'à repasser sous la limite | `PassiveExchangeNotifier`, `StorageSectionNotifier` |

## Le nettoyage

Deux moments déclenchent un nettoyage : la fin de chaque échange, et un changement de limite dans les paramètres.
Dans les deux cas, les scores de survie sont recalculés **avant**, car le nettoyage s'appuie sur eux.

```mermaid
sequenceDiagram
  participant N as StorageSectionNotifier
  participant L as SaveStorageLimitUsecase
  participant R as RecalculateSurvivalScoresUsecase
  participant E as EnforceStorageLimitUsecase
  participant S as StorageRepository
  participant C as ContentRepository
  participant D as DeleteContentsService

  N->>L: nouvelle limite
  L-->>N: Storage ou invalidLimit
  N->>R: recalculer
  N->>E: appliquer
  E->>S: get() puis getUsedSizeInBytes()
  loop au plus 20 tours, tant que poids > limite
    E->>C: getReceivedSummariesBySurvival(100)
    E->>E: prendre les premiers jusqu'à couvrir l'excédent estimé
    E->>D: DeleteContentsParams(ids)
    E->>S: releaseFreePages() puis getUsedSizeInBytes()
  end
  E-->>N: nombre de contenus supprimés
  N->>N: recharge le fil si au moins un contenu est parti
```

### `EnforceStorageLimitUsecase`

[`enforce_storage_limit.usecase.dart`](../../lib/logic/usecases/storage/enforce_storage_limit/enforce_storage_limit.usecase.dart)

**Besoin.** Ramener le poids **réel** de la base sous la limite.

**Pourquoi par tours ?** Le poids comparé à la limite est celui du fichier de la base, mesuré par
`getUsedSizeInBytes` : il compte aussi les réactions, les signatures et les index. Le poids de chaque contenu
(`sizeInBytes`) n'est qu'une estimation. Le use case supprime donc assez de contenus pour couvrir l'excédent estimé,
rend la place libérée (`releaseFreePages`), puis **remesure**. Il recommence jusqu'à passer sous la limite.

**Règles notables.**

- **Ordre de suppression** : du plus faible `survivalScore` au plus fort, le plus ancien d'abord à score égal (tri SQL
  du repository).
- **Les contenus de l'utilisateur ne sont jamais supprimés**, même s'ils dépassent la limite à eux seuls : ce sont les
  seuls qui n'existent peut-être nulle part ailleurs. Le repository ne propose que des contenus reçus.
- **Garde-fou** : au plus `maxStorageCleanupRounds` (20) tours de `storageCleanupBatchSize` (100) candidats. Si le
  poids ne baisse pas (données qui ne sont pas des contenus), le nettoyage s'arrête, et le prochain appel reprendra.
- **Mémoire « déjà vu »** : la suppression passe par [`DeleteContentsService`](services.md#deletecontentsservice). Sans
  elle, le prochain pair renverrait aussitôt les contenus supprimés, pour un nouveau nettoyage.
- Sans configuration enregistrée, la limite est `defaultMaxStorageSizeInBytes` (100 Mo).

| | |
| ------------ | ----------------------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `int` : nombre de contenus supprimés |
| Dépendances | `ContentRepository`, `StorageRepository`, `DeleteContentsService` |
| Config | `storageCleanupBatchSize = 100`, `maxStorageCleanupRounds = 20` |
| Échecs | `invalidData`, `storageError`, `unknown` (y compris traduits depuis le service) |

**Appelants.** `PassiveExchangeNotifier` après chaque échange : le nombre rendu est noté dans le journal d'échange
(`removedContents`). `StorageSectionNotifier.setLimit`, pour qu'une limite baissée libère l'espace sans attendre le
prochain échange.

`Storage` porte aussi une `CleanupStrategy` (`byPriority`, `byDate`, `byPriorityThenDate`). Ce use case ne la lit
pas : l'ordre est toujours celui du `survivalScore`.

### `RecalculateSurvivalScoresUsecase`

[`recalculate_survival_scores.usecase.dart`](../../lib/logic/usecases/storage/recalculate_survival_scores/recalculate_survival_scores.usecase.dart)

**Besoin.** Décider quoi supprimer en premier sans jamais perdre le plus précieux. La valeur d'un contenu change
avec le temps (il vieillit) et avec son usage (il rebondit vers d'autres téléphones) : le score doit être recalculé,
pas figé.

```text
ageScore      = 0.5 ^ (âge en jours / survivalHalfLifeDays de sa provenance)
bounceBonus   = 0.2 × min(bounce, 10) / 10
survivalScore = clamp(ageScore + bounceBonus, 0, 1)
```

| Provenance | Demi-vie de survie |
| ------------ | ------------------ |
| `public` | 7 jours |
| `subscribed` | 21 jours |
| `favorited` | 90 jours |
| `owned` | jamais recalculé, reste à `1.0` |

C'est la demi-vie la plus longue des trois scores : la valeur perçue d'un contenu s'érode lentement, alors que sa
priorité de diffusion retombe vite (voir [10-exchange.md](10-exchange.md)). Le bonus de rebonds reste faible et
plafonné : `bounce` vient des pairs et n'est pas vérifiable.

| | |
| ------------ | ------------------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `void` |
| Dépendances | `ContentRepository.getReceivedScoreSummaries`, `updateSurvivalScores` |
| Échecs | `invalidData`, `storageError`, `unknown` |

Comme les deux autres recalculs, il ne lit que les colonnes de la formule et ne réécrit que les scores qui changent.

**Appelants.** `PassiveExchangeNotifier` (après chaque échange) et `StorageSectionNotifier.setLimit`. Le commentaire
de la classe parle d'un « job périodique », qui n'existe pas aujourd'hui.

### `GetStorageUsecase`

[`get_storage.usecase.dart`](../../lib/logic/usecases/storage/get_storage/get_storage.usecase.dart)

| | |
| ------------ | -------------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `Storage` ; s'il n'existe pas, `defaultStorage` est **enregistré** puis rendu |
| Dépendances | `StorageRepository` (`get`, puis `save` si absent) |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `StorageSectionNotifier.build`, qui affiche la limite (repli sur 100 Mo en cas d'échec) |

### `SaveStorageLimitUsecase`

[`save_storage_limit.usecase.dart`](../../lib/logic/usecases/storage/save_storage_limit/save_storage_limit.usecase.dart)

**Besoin.** L'espace disponible et le volume de contenus croisés varient d'une personne à l'autre : la limite est
son choix. Mais elle reste bornée : trop basse, elle viderait le téléphone de tout contenu reçu ; trop haute, elle
chargerait trop de contenus.

| | |
| ------------ | -------------------------------------------------------------------------------------- |
| Params | `maxSizeInBytes` |
| Résultat | Le `Storage` enregistré (la stratégie existante est conservée) |
| Dépendances | `StorageRepository` |

| Échec | Quand |
| -------------- | --------------------------------------------------------------------- |
| `invalidLimit` | Hors de [1 Mo ; 1000 Mo] (`minStorageLimitInMegabytes`, `maxStorageLimitInMegabytes`) |
| `storageError` | `DataException` ou `DatasourceException` |
| `unknown` | Erreur imprévue |

La vérification des bornes est faite **avant** le `try` : c'est une garde pure, sans accès aux données.

**Appelant.** `StorageSectionNotifier.setLimit`, qui enchaîne ensuite recalcul et nettoyage.
