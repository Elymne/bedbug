# Réactions et commentaires

Deux façons de répondre à un contenu. La réaction est la forme courte et visible : un petit bedbug qui dit quelque
chose. Le commentaire est la forme longue. Les deux sont des entités à part du contenu.

Code : [`lib/infra/resources/content/reaction/`](../../lib/infra/resources/content/reaction/) et
[`lib/infra/resources/content/comment/`](../../lib/infra/resources/content/comment/). Lecture et écriture :
[../repositories/](../repositories/).

## Pourquoi des entités à part

Une réaction pourrait être une liste dans le contenu. Mais alors, chaque nouvelle réaction obligerait à renvoyer tout
le contenu (et son dessin) aux pairs. Séparée, une réaction voyage seule, et un pair qui a déjà le contenu ne reçoit
que les réactions plus récentes.

```mermaid
classDiagram
    class Content
    class Reaction {
        contentId
        authorId
        avatarFrames : List~String~
        bubbleText
        colorArgb?
        ghostSpeed
        avatarFrameSpeed
        bubbleFont : TextFont
        isValidBubble(text)$
    }
    class Comment {
        contentId
        signatureId
        body
        isValidBody(body)$
    }
    Content "1" --> "0..200" Reaction : contentId
    Content "1" --> "0..100" Comment : contentId
```

En base, `reactions.content_id` et `comments.content_id` référencent `contents` avec `ON DELETE CASCADE` : supprimer
un contenu supprime ses réactions et ses commentaires.

## `Reaction`

Fichier : [`reaction.entity.dart`](../../lib/infra/resources/content/reaction/reaction.entity.dart).

Une réaction est un **bedbug** (une petite icône en texte, comme `(◕‿◕)`) animé d'un effet ghost, avec une bulle de
texte au-dessus.

| Champ              | Type           | Sens                                                                        |
| ------------------ | -------------- | --------------------------------------------------------------------------- |
| `contentId`        | `String`       | Contenu visé                                                                |
| `authorId`         | `String`       | Signature qui a réagi                                                       |
| `avatarFrames`     | `List<String>` | Frames du bedbug, affichées tour à tour. Une seule : il reste fixe          |
| `bubbleText`       | `String`       | Ce que dit le bedbug                                                        |
| `colorArgb`        | `int?`         | Couleur de l'effet ghost, `null` pour celle de l'app                        |
| `ghostSpeed`       | `double`       | Intensité du ghost (multiplicateur, 1 = normal)                              |
| `avatarFrameSpeed` | `double`       | Vitesse de défilement des frames (multiplicateur, 1 = normal)               |
| `bubbleFont`       | `TextFont`     | Police de la bulle                                                          |

Quelques choix à comprendre :

- **Les frames sont stockées telles quelles**, pas comme un numéro dans le catalogue de bedbugs. Un pair qui a une
  autre version du catalogue voit quand même le bon bedbug, animé.
- **La couleur et la police sont choisies à chaque réaction**, indépendamment de la signature : on peut réagir en
  rouge colère ou en bleu tristesse, et un « NOOON » ne s'écrit pas dans la même police qu'un « trop mignon ».
- **Une seule réaction par auteur et par contenu.** En reposter une la remplace ; entre deux versions reçues, la plus
  récente (`updatedAt`) gagne. C'est `MergeReactionsService` qui applique cette règle (voir
  [../usecases/](../usecases/)).
- **L'auteur d'une réaction ne voyage pas.** À l'import, `authorId` prend la valeur de l'`id` de la réaction : son
  auteur réutilise le même `id` quand il la modifie, ce qui suffit à reconnaître « la même réaction, en plus récent ».
  Une réaction reçue ne remplace jamais celle de l'utilisateur.

### `Reaction.isValidBubble(text)`

Une bulle est valide si elle est non vide, sur une seule ligne, et fait au plus `maxReactionBubbleLength` caractères.
La longueur est comptée en runes (caractères Unicode), pas en unités UTF-16 : un emoji ne compte pas double. La règle
s'applique au formulaire (`ReactionBubbleValidator`), à l'enregistrement et à la réception d'un pair.

Le bedbug d'une réaction est vérifié par la même règle que celui d'une signature :
`Signature.isValidAvatarFrames` (voir [06-signature.md](06-signature.md)). Les bornes de `ghostSpeed` et
`avatarFrameSpeed` viennent aussi de [`signature.config.dart`](../../lib/infra/resources/signature/signature/signature.config.dart).

### Pourquoi plafonner

Sans identité vérifiable, rien n'empêche un pair de fabriquer des milliers de réactions sous des auteurs inventés. On
ne peut pas les trier entre vraies et fausses : on ne peut que **borner leur nombre**. Au-delà de
`maxReactionsPerContent`, les plus anciennes sont écartées. Le poids des réactions d'un contenu reste ainsi sous
~200 Ko.

### Constantes

[`reaction.config.dart`](../../lib/infra/resources/content/reaction/reaction.config.dart).

| Constante                 | Valeur | Sens                                                                      |
| ------------------------- | ------ | ------------------------------------------------------------------------- |
| `maxReactionBubbleLength` | 250    | Une phrase, pas un commentaire : une réaction reste sous ~1 Ko            |
| `maxReactionsPerContent`  | 200    | Réactions gardées par contenu, les plus récentes                          |

## `Comment`

Fichier : [`comment.entity.dart`](../../lib/infra/resources/content/comment/comment.entity.dart).

| Champ         | Type     | Sens                         |
| ------------- | -------- | ---------------------------- |
| `contentId`   | `String` | Contenu commenté             |
| `signatureId` | `String` | Signature qui a commenté     |
| `body`        | `String` | Texte, sauts de ligne permis |

Contrairement à une réaction, une signature peut laisser **plusieurs** commentaires sur un même contenu.

`Comment.isValidBody(body)` : non vide, au plus `maxCommentLength` runes. Les sauts de ligne sont autorisés, puisqu'un
commentaire développe un avis.

[`comment.config.dart`](../../lib/infra/resources/content/comment/comment.config.dart) :

| Constante               | Valeur | Sens                                                       |
| ----------------------- | ------ | ---------------------------------------------------------- |
| `maxCommentLength`      | 500    | Un commentaire reste sous ~2 Ko                            |
| `maxCommentsPerContent` | 100    | Commentaires gardés par contenu, pour rester sous ~200 Ko  |

**État actuel** : l'entité, sa table et ses use cases (`SaveCommentUsecase`, `GetContentCommentsUsecase`) existent,
mais aucun écran ne les affiche, et les commentaires ne font pas encore partie des échanges entre pairs. Ils
reviendront dans une version ultérieure.

## Liens avec les autres données

- `authorId` (réaction) et `signatureId` (commentaire) désignent une `Signature`, sans clé étrangère. Une signature
  inconnue s'affiche comme anonyme.
- Le nombre de réactions d'un contenu et la date de la plus récente remontent dans `ContentDetailed` et
  `ContentSummary` (voir [01-content-contenus.md](01-content-contenus.md)).
