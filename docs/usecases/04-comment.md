# Scope `comment` : les commentaires, en attente

Les commentaires existent dans la logique métier et dans la base, mais **ils ont été retirés de l'interface** jusqu'à
une V2. Aucun notifier ni widget de `lib/application/` n'appelle ces use cases : seuls les tests d'intégration
([`comment_usecases_test.dart`](../../test/integration/comment_usecases_test.dart)) les exercent. Ils ne voyagent
pas non plus pendant un échange : le lot échangé ne contient que contenus, réactions et signatures.

Garde-les en tête si tu touches aux contenus : un commentaire est rattaché à son contenu par `ON DELETE CASCADE`, et
part donc avec lui (voir [`DeleteContentsService`](services.md#deletecontentsservice)). L'entité est décrite dans
[`../entites/`](../entites/).

Dossier : [`lib/logic/usecases/comment/`](../../lib/logic/usecases/comment/).

| Use case | En une ligne | Appelé par |
| ---------------------------- | -------------------------------------------------- | --------------------- |
| `SaveCommentUsecase` | Enregistrer un commentaire dans le plafond du contenu | aucun (tests seulement) |
| `GetContentCommentsUsecase` | Charger les commentaires d'un contenu, mélangés | aucun (tests seulement) |

### `SaveCommentUsecase`

[`save_comment.usecase.dart`](../../lib/logic/usecases/comment/save_comment/save_comment.usecase.dart)

**Besoin.** Les commentaires sont conçus pour circuler de pair à pair, sans identité vérifiable. Ce use case doit être
le seul point d'entrée, qu'ils viennent de l'utilisateur ou, plus tard, d'un pair. Il garantit :

- un corps non vide et de longueur bornée (`Comment.isValidBody`, après `trim`) : un commentaire reçu ne passe par
  aucun formulaire ;
- un même commentaire reçu plusieurs fois (même identifiant) n'est enregistré qu'une fois ;
- un contenu garde ses `maxCommentsPerContent` (100) commentaires les plus récents.

L'insertion et l'élagage sont faits ensemble, dans une transaction, par `CommentRepository.addOneKeepingLatest` : une
panne entre les deux ne peut pas laisser un contenu au-delà de son plafond.

| | |
| ------------ | -------------------------------------------------------------------------- |
| Params | `comment` (avant normalisation) |
| Résultat | Le `Comment` stocké : celui déjà présent si l'identifiant était connu |
| Dépendances | `CommentRepository` |

| Échec | Quand |
| ---------------- | ---------------------------------------------- |
| `invalidComment` | Corps vide ou trop long |
| `storageError` | `DataException` ou `DatasourceException` |
| `unknown` | Erreur imprévue |

### `GetContentCommentsUsecase`

[`get_content_comments.usecase.dart`](../../lib/logic/usecases/comment/get_content_comments/get_content_comments.usecase.dart)

**Besoin.** Même logique que les réactions : les commentaires sont mélangés plutôt que triés, pour qu'aucun ne soit
favorisé par sa date ou son auteur.

| | |
| ------------ | -------------------------------------------------------- |
| Params | `contentId` |
| Résultat | `List<Comment>`, dans un ordre aléatoire |
| Dépendances | `CommentRepository.getAllByContentId`, `Random` |
| Échecs | `invalidData`, `storageError`, `unknown` |
