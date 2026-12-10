# Scope `reaction` : réagir à un contenu

Une réaction est un petit bedbug animé avec une bulle de texte, posé sur un contenu. Elle est stockée à part du
contenu et voyage seule entre pairs. L'entité est décrite dans [`../entites/`](../entites/). Les règles qui bornent
les réactions (validité, une par auteur, plafond de 200 par contenu) sont toutes dans
[`MergeReactionsService`](services.md#mergereactionsservice) : ce scope s'en sert au lieu de les recopier.

Dossier : [`lib/logic/usecases/reaction/`](../../lib/logic/usecases/reaction/).

| Use case | En une ligne | Appelé par |
| ------------------------------- | --------------------------------------------- | -------------------------------------- |
| `SaveReactionUsecase` | Enregistrer la réaction de l'utilisateur | `ReactionComposerSheetNotifier` |
| `CountContentReactionsUsecase` | Relire le nombre de réactions d'un contenu | `ReactionComposerSheetNotifier` |
| `GetContentReactionsUsecase` | Charger les réactions d'un contenu, mélangées | `ContentReactionsSectionNotifier` |

## Réagir depuis la page de détail

```mermaid
sequenceDiagram
  participant N as ReactionComposerSheetNotifier
  participant S as SaveReactionUsecase
  participant M as MergeReactionsService
  participant C as CountContentReactionsUsecase
  participant L as ReactionCountChangesNotifier

  N->>S: Reaction(id réutilisé, authorId: local)
  S->>M: lot d'une réaction
  M-->>S: [réaction conservée] ou [null]
  S-->>N: Right(reaction) ou invalidReaction
  N->>N: recharge la section des réactions
  N->>C: contentId
  C-->>N: nombre de réactions
  N->>L: publish(contentId, nombre)
  Note over L: les listes restées dessous (fil, recherche) mettent à jour leur tuile
```

### `SaveReactionUsecase`

[`save_reaction.usecase.dart`](../../lib/logic/usecases/reaction/save_reaction/save_reaction.usecase.dart)

**Besoin.** Une réaction de l'utilisateur ne doit pas pouvoir contourner les règles qui bornent les réactions d'un
contenu. Le use case ne fait donc qu'appeler `MergeReactionsService` avec un lot d'une seule réaction, exactement
comme l'import d'un échange le fait avec des centaines.

| | |
| ------------ | ---------------------------------------------------------- |
| Params | `reaction` (avant normalisation) |
| Résultat | La `Reaction` **conservée** pour l'auteur, après normalisation |
| Dépendances | [`MergeReactionsService`](services.md#mergereactionsservice) |

| Échec | Quand |
| ----------------- | ---------------------------------------------------------------------- |
| `invalidReaction` | Le service rend `null` : le bedbug contient un mot, ou la bulle est invalide |
| `storageError` | Traduit depuis `MergeReactionsFailure.storageError` |
| `unknown` | Traduit depuis le service, ou erreur imprévue |

**Une règle portée par l'appelant.** `ReactionComposerSheetNotifier` réutilise l'**identifiant** de la réaction
précédente de l'utilisateur quand il la modifie. Pourquoi ? Les réactions partent sans auteur vers les pairs ; chez
eux, c'est l'identifiant qui joue le rôle d'auteur, et qui permet à la nouvelle version de remplacer l'ancienne. Voir
l'import dans [10-exchange.md](10-exchange.md).

### `CountContentReactionsUsecase`

[`count_content_reactions.usecase.dart`](../../lib/logic/usecases/reaction/count_content_reactions/count_content_reactions.usecase.dart)

**Besoin.** Le nombre de réactions est affiché jusque dans les tuiles du fil. Après une réaction, seul ce nombre
change : le relire suffit, sans charger toutes les réactions ni relire la liste entière. Il est **relu** plutôt que
deviné, car la réaction a pu en ajouter une, remplacer celle de l'utilisateur, ou en faire sortir une autre du plafond.

| | |
| ------------ | ------------------------------------- |
| Params | `contentId` |
| Résultat | `int` |
| Dépendances | `ReactionRepository.countByContentId` |
| Échecs | `storageError`, `unknown` |

**Appelant.** `ReactionComposerSheetNotifier._publishReactionCount`, qui publie le nombre dans
`ReactionCountChangesNotifier`. Un échec est sans gravité : la liste garde son ancien nombre jusqu'au prochain
rechargement. Le principe des `<Thing>ChangesNotifier` est posé dans [`../../CLAUDE.md`](../../CLAUDE.md) (section
« Notifiers ») ; les écrans qui s'en servent sont dans [`../vues/`](../vues/).

### `GetContentReactionsUsecase`

[`get_content_reactions.usecase.dart`](../../lib/logic/usecases/reaction/get_content_reactions/get_content_reactions.usecase.dart)

**Besoin.** La page de détail affiche les réactions d'un contenu. Elles sont **mélangées** plutôt que triées : sans
classement, aucune réaction n'est favorisée par sa date ou son auteur, et chaque visite en met d'autres en avant.

| | |
| ------------ | ------------------------------------------------------------------------- |
| Params | `contentId` |
| Résultat | `List<Reaction>`, dans un ordre aléatoire (`shuffle` avec un `Random` injecté) |
| Dépendances | `ReactionRepository.getAllByContentId`, `Random` |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `ContentReactionsSectionNotifier` |

Le `Random` est injecté par le provider plutôt que créé dans la méthode : un test peut ainsi fixer la graine et
vérifier un ordre précis.
