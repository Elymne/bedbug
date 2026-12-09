# Les services

Un service est une suite d'opérations que plusieurs use cases devraient sinon recopier. Il a la même forme qu'un use
case (`call(params)`, `Either`, failure typée, catch-all journalisé), mais ce sont des use cases qui l'appellent :
l'application ne le voit jamais. Pour le principe, voir le [README](README.md#use-case-service--pourquoi-deux-mots).

| Service | Besoin factorisé | Appelé par |
| ---------------------- | ----------------------------------------------------------- | ----------------------------------------------------------------- |
| `DeleteContentsService` | Supprimer un contenu sans laisser d'orphelin ni le voir revenir | `DeleteOwnContent`, `EnforceStorageLimit`, `DeleteUntrustedContents` |
| `MergeReactionsService` | Intégrer des réactions en respectant leurs plafonds | `SaveReaction`, `ImportExchangeBundle` |

## `DeleteContentsService`

Source : [`delete_contents.service.dart`](../../lib/logic/services/content/delete_contents/delete_contents.service.dart).

### Le besoin

Un contenu disparaît pour trois raisons : son auteur le supprime, le stockage est plein, ou il pointe vers un domaine
que l'utilisateur n'accepte pas. Dans les trois cas, il faut faire **exactement** la même chose :

- supprimer ses réactions, ses commentaires et sa trace d'affichage, sinon ils resteraient orphelins ;
- le mémoriser comme **déjà vu** (`seen_contents`). Sans cette mémoire, le prochain pair qui le propose le ferait
  retélécharger, et le nettoyage le supprimerait de nouveau, en boucle.

### Les étapes

1. Liste vide : succès immédiat, aucune requête.
2. Un seul appel : `ContentRepository.deleteManyAsSeen(contentIds, now)`.

C'est tout, et c'est voulu. Les données rattachées partent par `ON DELETE CASCADE` dans la base, et la mémoire « déjà
vu » est écrite dans le même batch drift (atomique) que la suppression : une coupure ne peut pas laisser un contenu
supprimé mais oublié. Un identifiant déjà absent est sans effet, sinon d'être mémorisé. Le détail de la méthode est
dans [`../repositories/`](../repositories/).

### Params, résultat, échecs

| | |
| --------- | -------------------------------------------------- |
| Params | `DeleteContentsParams(contentIds: List<String>)` |
| Résultat | `void` |
| `storageError` | `DataException` ou `DatasourceException` du repository |
| `unknown` | Erreur imprévue, journalisée |

### Les appelants

| Use case | Ce qu'il choisit avant d'appeler le service | Doc |
| ------------------------------ | -------------------------------------------------------------- | -------------------------------- |
| `DeleteOwnContentUsecase` | Un seul contenu, vérifié comme créé sur ce téléphone | [01-content.md](01-content.md) |
| `EnforceStorageLimitUsecase` | Les contenus reçus de plus faible `survivalScore` | [07-storage.md](07-storage.md) |
| `DeleteUntrustedContentsUsecase` | Les contenus reçus dont une URL n'est dans aucune liste | [08-trust.md](08-trust.md) |

Chacun traduit `storageError` et `unknown` dans ses propres échecs.

## `MergeReactionsService`

Source : [`merge_reactions.service.dart`](../../lib/logic/services/reaction/merge_reactions/merge_reactions.service.dart).

### Le besoin

Une réaction arrive par deux chemins : l'utilisateur la poste, ou un pair l'envoie. Les mêmes règles doivent valoir
dans les deux cas, sinon un pair pourrait contourner ce que le formulaire impose :

- **Validité** : la réaction reçue ne passe par aucun formulaire. Le bedbug est découpé en frames nettoyées, et la
  réaction est écartée si une frame contient un mot (`Signature.isValidAvatarFrames`) ou si la bulle est invalide
  (`Reaction.isValidBubble`). Les vitesses du ghost et de l'animation sont ramenées dans leurs bornes plutôt que
  refusées : une valeur extrême ne doit ni figer ni faire planter l'animation.
- **Une réaction par auteur et par contenu** : la nouvelle remplace l'ancienne, **sauf** si l'ancienne est au moins
  aussi récente (`updatedAt`). Une version périmée relayée par un pair n'écrase pas la dernière.
- **Plafond par contenu** : un contenu garde ses `maxReactionsPerContent` (200) réactions les plus récentes. Son poids
  reste borné quoi qu'envoient les pairs.

Une réaction invalide n'est **pas** un échec : elle est écartée, pour ne pas faire tomber le reste du lot.

### Pourquoi par lot

Un échange apporte des centaines de réactions. Les traiter une à une coûterait plusieurs requêtes chacune, et une
coupure pourrait laisser un contenu à moitié fusionné. Le service travaille donc en trois temps :

```mermaid
sequenceDiagram
  participant UC as Use case appelant
  participant S as MergeReactionsService
  participant R as ReactionRepository

  UC->>S: call(reactions)
  S->>S: normaliser chaque réaction (null si invalide)
  S->>R: getAllByContentIds(contenus concernés)
  R-->>S: réactions existantes
  S->>S: fusionner en mémoire, dans l'ordre reçu
  Note over S: chaque réaction voit celles qui la précèdent dans le lot
  S->>R: addReplacing(nouvelles, idsRetirés)
  Note over R: un seul batch drift, atomique
  S-->>UC: Right(réactions conservées ou null)
```

Seules les réactions réellement nouvelles sont écrites : une réaction déjà en base et restée telle quelle est la même
instance (`identical`), et le service la saute. Les réactions qui sortent du plafond, ou remplacées par une version
plus récente du même auteur, sont retirées dans la même transaction.

### Params, résultat, échecs

| | |
| --------- | ------------------------------------------------------------------------------------------------- |
| Params | `MergeReactionsParams(reactions: List<Reaction>)`, dans l'ordre où elles doivent être intégrées |
| Résultat | `List<Reaction?>`, même ordre que l'entrée : la réaction **conservée** pour son auteur, ou `null` si écartée |
| `storageError` | Erreur de stockage : **aucune** réaction du lot n'a été écrite |
| `unknown` | Erreur imprévue, journalisée |

Le résultat n'est pas forcément la réaction passée : si l'auteur avait déjà une version plus récente, c'est elle qui
est rendue. Une réaction plus ancienne que toutes celles que le plafond garde est rendue puis aussitôt écartée par le
plafond.

### Les appelants

| Use case | Ce qu'il fait du résultat | Doc |
| ------------------------------ | ------------------------------------------------------------------------- | ---------------------------------- |
| `SaveReactionUsecase` | Lot d'une réaction : `null` devient `SaveReactionFailure.invalidReaction` | [03-reaction.md](03-reaction.md) |
| `ImportExchangeBundleUsecase` | Compte les `null` comme réactions écartées ; un échec écarte tout le lot | [10-exchange.md](10-exchange.md) |

## Quand créer un nouveau service

Crée un service quand **deux use cases au moins** doivent enchaîner la même suite d'opérations, et que cette suite
porte une règle métier (pas seulement un appel de repository). Si la logique ne sert qu'à un use case, c'est une
méthode privée de ce use case. Si c'est une règle pure et synchrone sur une seule ressource, c'est une méthode
statique de l'entité. Le pas à pas est dans [11-nouveau-usecase.md](11-nouveau-usecase.md).
