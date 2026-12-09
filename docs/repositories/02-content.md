# Scope `content`

C'est le plus gros scope : les contenus et tout ce qui s'y accroche. Il vit dans
[`lib/infra/resources/content/`](../../lib/infra/resources/content/). Retour au [sommaire](README.md).

| Repository | Table | Ce qu'il garde |
| ------------------------- | ---------------------- | ----------------------------------------------------- |
| `ContentRepository` | `contents` | Les contenus, les miens et ceux reçus |
| `ReactionRepository` | `reactions` | Les réactions posées sur un contenu |
| `CommentRepository` | `comments` | Les commentaires d'un contenu |
| `SeenContentRepository` | `seen_contents` | Les contenus déjà reçus ou supprimés, pour ne pas les retélécharger |
| `ViewedContentRepository` | `viewed_contents` | Les contenus que l'utilisateur a eus à l'écran |
| `StorageRepository` | `storage_settings` | La limite de stockage, et le poids réel de la base |
| `TrustSettingsRepository` | `trust_settings_store` | Les domaines de confiance des médias et des liens |
| `DrawingDraftRepository` | `drawing_drafts` | Le dessin en cours dans l'éditeur |

Les champs des entités (`Content` et ses sous-types, `Reaction`, `Comment`…) sont dans [../entites/](../entites/).

## `ContentRepository`

Fichiers :
[`content.repository.dart`](../../lib/infra/resources/content/content/content.repository.dart),
[`content.repository.drift.dart`](../../lib/infra/resources/content/content/content.repository.drift.dart),
[`content.mapper.drift.dart`](../../lib/infra/resources/content/content/content.mapper.drift.dart).

Une règle structure tout le contrat : **supprimer un contenu suffit à tout nettoyer**. Ses réactions, ses commentaires
et sa trace d'affichage partent avec lui par `ON DELETE CASCADE`. Aucun use case n'a besoin de les supprimer à la main.

### Les méthodes

**Écrire**

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ------------------- | ------------------------------------------------------------ | -------------------------------------------- |
| `addOne` | Enregistre un contenu et note sa date de réception (`stored_at`). Upsert : un contenu déjà présent est mis à jour sans perdre ses réactions | `SaveContentUsecase`, `ImportExchangeBundleUsecase` |
| `updateBroadcastScores` | Remplace le score de diffusion de plusieurs contenus, et lui seul | `RecalculateBroadcastScoresUsecase` |
| `updateSurvivalScores` | Idem pour le score de survie | `RecalculateSurvivalScoresUsecase` |
| `updateDisplayScores` | Idem pour le score d'affichage | `RecalculateDisplayScoresUsecase` |
| `deleteManyAsSeen` | Supprime des contenus **et** les note comme déjà vus, dans la même transaction | `DeleteContentsService` |
| `deleteAll` | Vide tous les contenus (et, par cascade, tout ce qui s'y accroche) | `ClearContentsUsecase` |

Les trois `update*Scores` existent séparément parce que chaque score est recalculé par un use case différent, à un
moment différent. Un contenu absent (supprimé entre la lecture et l'écriture) est ignoré sans erreur.

`deleteManyAsSeen` est atomique pour une raison précise : un contenu supprimé sans être noté comme vu serait
retéléchargé au prochain échange. `DeleteContentsService` est lui-même utilisé par `DeleteOwnContentUsecase`,
`DeleteUntrustedContentsUsecase`, `EnforceStorageLimitUsecase` et `ImportExchangeBundleUsecase`.

**Lire pour afficher** (retournent des `ContentDetailed`)

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ----------------------------- | ------------------------------------------------------------ | -------------------------------- |
| `getHomeFeedPage` | Une page du fil d'accueil, figé au début de la session de lecture | `GetHomeFeedUsecase` |
| `getPageMatchingTitleOrFlair` | Une page des contenus dont le titre ou le flair contient la saisie | `GetFilteredContentsUsecase` |
| `getPageByFlair` | Une page des contenus d'un flair exact | `GetContentsByFlairUsecase` |
| `getPageBySignatures` | Une page des contenus de plusieurs signatures | `GetContentsBySignaturesUsecase` |
| `getAllDetailedByOrigin` | Tous les contenus d'une provenance (mes contenus), du plus récent au plus ancien | `GetOwnContentsUsecase` |
| `getDetailedByIds` | Les contenus demandés, dans l'ordre demandé | `BuildExchangeBundleUsecase` |
| `getById` | Un contenu brut, ou `null` | `DeleteOwnContentUsecase` |

**Lire pour l'échange et le stockage** (retournent des projections légères)

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| --------------------------------- | -------------------------------------------------------- | ---------------------------------------- |
| `getTopSummariesByBroadcastScore` | Les N contenus les plus prioritaires à proposer | `BuildExchangeOfferUsecase` |
| `getRandomSummariesExcluding` | N contenus tirés au hasard, hors ceux déjà choisis | `BuildExchangeOfferUsecase` |
| `getSummariesByIds` | Le résumé des contenus d'une offre reçue que je possède | `SelectFromExchangeOfferUsecase` |
| `getExistingIds` | Parmi des identifiants, ceux que je possède déjà | `ImportExchangeBundleUsecase` |
| `getReceivedSummariesBySurvival` | Les contenus reçus à supprimer en premier | `EnforceStorageLimitUsecase` |
| `getReceivedScoreSummaries` | Les colonnes de score de tous les contenus reçus | Les trois `Recalculate*ScoresUsecase` |
| `getReceivedUrlSummaries` | Les adresses de tous les liens et médias reçus | `DeleteUntrustedContentsUsecase` |
| `getFlairsStartingWith` | Le flair de chaque contenu qui commence par la saisie | `GetFlairSuggestionsUsecase` |

Les méthodes `getReceived*` excluent les contenus de l'utilisateur (`origin != owned`) : leurs scores sont fixes, ils
ne sont jamais supprimés par la limite de stockage, et ils ne sont pas filtrés par les réglages de confiance.

`getFlairsStartingWith` retourne un flair **par contenu**, doublons compris : c'est le use case qui regroupe et classe
les suggestions par fréquence.

Le rôle de chaque contenu dans l'échange (offre, sélection, import) est raconté dans [../exchange/](../exchange/).

### Les entités de lecture : `Detailed` et `Summary`

Une lecture qui a besoin de plusieurs tables obtient sa propre entité, construite par **une seule requête** dans le
repository. Le use case ne recolle jamais des lectures indépendantes. Les champs de ces entités sont dans
[../entites/](../entites/).

| Entité | Fichier | Construite par |
| --------------------- | --------------------------------------- | -------------------------------------------------------- |
| `ContentDetailed` | `content.entity.detailed.dart` | `contents` + signature jointe + nombre de réactions + vue |
| `ContentSummary` | `content.entity.summary.dart` | `contents` + `reactions` groupées : poids, nombre, dernière réaction |
| `ContentScoreSummary` | `content_score.entity.summary.dart` | Les seules colonnes des formules de score |
| `ContentUrlSummary` | `content_url.entity.summary.dart` | Les seules colonnes d'adresses des liens et médias |

**`ContentDetailed`** sort de `_detailedSelect` :

```dart
return _database.select(contents).join([leftOuterJoin(signatures, signatures.id.equalsExp(contents.signatureId))])
  ..addColumns([_reactionCount, isViewed]);
```

- La signature est jointe **à gauche** : un contenu anonyme, ou dont la signature est inconnue, est lu sans elle.
- Le nombre de réactions est une sous-requête `COUNT` corrélée, servie par l'index `reactions_content_id`.
- `isViewed` est un `EXISTS` sur `viewed_contents`. Pour le fil, il ne compte que les vues antérieures au début de la
  session (`_isViewedBefore(feedStartedAt)`). Pour les autres listes, toutes les vues (`_isViewedEver`).

**`ContentSummary`** sort de `_summarySelect` : une jointure à gauche sur `reactions` sans lire ses colonnes
(`useColumns: false`), un `GROUP BY contents.id`, puis `COUNT` et `MAX(updated_at)`. L'échange s'en sert pour décider
si un pair a des réactions plus récentes ou plus nombreuses que les miennes, et donc si ses réactions valent d'être
redemandées.

**`ContentScoreSummary`** et **`ContentUrlSummary`** utilisent `selectOnly` avec une liste de colonnes. Le but est de ne
jamais lire `drawing_data` : SQLite ne charge pas les pages de débordement d'un dessin que la requête ne demande pas.
Le recalcul des scores parcourt tous les contenus reçus, ce gain compte.

### La pagination par curseur

Les listes qui défilent sont lues page par page avec `CursorPage<T>`
([`cursor_page.dart`](../../lib/core/domain/cursor_page.dart)). Jamais avec `OFFSET` : pendant que l'utilisateur fait
défiler, un échange peut ajouter des contenus ou un recalcul déplacer des scores. Un décalage donnerait alors des
doublons ou des trous.

Le principe (keyset) : la page suivante commence **après** le dernier élément de la page précédente, dans l'ordre de
tri. L'ordre est `display_score DESC, id ASC`. L'identifiant départage les scores égaux, pour que l'ordre soit total.

```dart
Expression<bool> _isAfterByScore(double displayScore, String id) {
  return contents.displayScore.isSmallerThanValue(displayScore) |
      (contents.displayScore.equals(displayScore) & contents.id.isBiggerThanValue(id));
}
```

Pour savoir s'il reste une page, la requête demande `limit + 1` lignes. Si elle en reçoit plus que `limit`, elle garde
les `limit` premières et fabrique un curseur à partir de la dernière. Sinon, `nextCursor` vaut `null`.

Le curseur est **opaque** : un tableau JSON de chaînes, encodé en base64 URL. Seul le repository sait le relire. Un
curseur illisible lève une `DataException`. Le score y est écrit en texte : la représentation la plus courte d'un
`double` Dart se relit à l'identique, ce qui garantit l'égalité exacte avec la valeur stockée.

| Curseur | Champs | Utilisé par |
| -------------- | ---------------------------- | --------------------------------------------------- |
| `_ScoreCursor` | score, id | Recherche, pages par flair et par signature |
| `_FeedCursor` | déjà lu ?, score, id | Fil d'accueil |

La taille de page vient de `contentPageSize` (30, dans `content.config.dart`).

### Le fil d'accueil, figé

`getHomeFeedPage` a deux contraintes de plus :

1. **Les non lus d'abord.** Un contenu est « lu » s'il est à l'utilisateur ou s'il a été vu avant le début de la
   session. Le tri devient `isRead ASC, display_score DESC, id ASC`. Le groupe est une expression SQL, pour que le tri
   et la reprise après le curseur se fassent dans la même requête.
2. **Rien ne bouge pendant la lecture.** Seuls les contenus reçus au plus tard à `feedStartedAt` sont lus
   (`stored_at <= feedStartedAt`), et seules les vues antérieures comptent. Marquer un contenu comme vu, ou en recevoir
   un nouveau, ne déplace rien d'une page à l'autre.

La reprise dépend du groupe du dernier élément :

```dart
if (cursor.isRead) {
  query.where(isRead & isAfterInGroup);   // on reste dans le groupe des lus
}
if (!cursor.isRead) {
  query.where(isRead | isAfterInGroup);   // la suite des non lus, puis tous les lus
}
```

C'est `stored_at`, et non `created_at`, qui fige le fil : `created_at` est la date de l'auteur d'origine, qui peut être
bien antérieure à l'arrivée du contenu sur ce téléphone.

### Les autres requêtes notables

**Recherche sans `LIKE`.** `getPageMatchingTitleOrFlair` cherche avec `instr(search_title, ?) > 0`. La colonne
`search_title` est le titre mis en minuscules **en Dart**, à l'écriture. Pourquoi : le `lower()` de SQLite ignore les
lettres non ASCII (`É` resterait `É`), et `LIKE` donnerait un sens aux `%` et `_` saisis. Le flair est déjà stocké
normalisé : la saisie est normalisée de la même façon (`/france` trouve `france`).

**Suggestions de flair.** `getFlairsStartingWith` compare `substr(flair, 1, n) = ?`, pour la même raison : pas de
jokers. Elle est appelée à chaque frappe, donc elle ne lit que la colonne `flair`.

**Tirage au hasard reproductible.** `getRandomSummariesExcluding` lit seulement les identifiants des candidats,
**triés**, puis les mélange en Dart avec le `Random` reçu. Trier d'abord garantit qu'un même générateur donne
toujours le même tirage, ce qui rend les tests déterministes. Seuls les contenus tirés sont ensuite résumés.

**Suppressions par paquets.** `deleteManyAsSeen` découpe la liste en paquets de 500 identifiants
(`_maxIdsPerStatement`) : une suppression de masse resterait sinon proche de la limite de variables d'une requête
SQLite. Le tout est dans un seul `batch`, donc une seule transaction :

```dart
await _database.batch((batch) {
  batch.insertAllOnConflictUpdate(_database.seenContents, [...]);
  for (var start = 0; start < ids.length; start += _maxIdsPerStatement) {
    batch.deleteWhere(_database.contents, (table) => table.id.isIn(chunk));
  }
});
```

**Mises à jour de score étroites.** `_updateScores` écrit un `ContentsCompanion` qui ne contient **que** la colonne du
score. Réécrire toute la ligne réécrirait aussi le dessin, pour rien. Toutes les mises à jour d'un lot partagent la même
requête préparée, dans un seul `batch`.

**Upsert sans `REPLACE`.** `addOne` insère avec `onConflict: DoUpdate(...)`. Un `INSERT OR REPLACE` supprimerait d'abord
la ligne, et la cascade emporterait ses réactions et ses commentaires. La mise à jour reprend tous les champs **sauf**
`stored_at` : le mapper ne met cette colonne que si on lui passe une date (`Value.absentIfNull(storedAt)`), et la
branche de mise à jour n'en passe pas.

### Le mapper

`ContentDriftMapper` passe d'une ligne unique à quatre sous-types de `Content` (`TextContent`, `LinkContent`,
`MediaContent`, `DrawingContent`), selon la colonne `type` :

- À l'écriture, il calcule `search_title` (titre en minuscules) et encode le dessin avec `DrawingBinaryCodec`, le même
  format que celui de l'échange.
- Les médias sont stockés en deux listes JSON parallèles (`media_urls`, `media_kinds`). Un genre manquant est relu comme
  `MediaKind.image`.
- Un lien sans titre est relu avec son adresse comme titre.
- Un `type`, une provenance ou un tag inconnus lèvent une `DataException`.

### Les constantes : `content.config.dart`

| Constante | Valeur | Rôle |
| ------------------- | ------ | ----------------------------------------------------- |
| `contentPageSize` | 30 | Contenus par page dans les listes qui défilent |
| `maxFlairLength` | 32 | Longueur maximale d'un flair, saisi ou reçu |
| `maxMediaPerContent` | 10 | Médias maximum dans un `MediaContent` |
| `flairPrefix` | `f/` | Préfixe d'affichage d'un flair |

## `ReactionRepository`

Fichiers :
[`reaction.repository.dart`](../../lib/infra/resources/content/reaction/reaction.repository.dart),
[`reaction.repository.drift.dart`](../../lib/infra/resources/content/reaction/reaction.repository.drift.dart).

Une réaction n'a pas de `update` : une réaction remplacée est supprimée, puis la nouvelle est enregistrée sous son
propre identifiant.

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| -------------------- | ---------------------------------------------------------------- | ----------------------------------- |
| `addReplacing` | Enregistre un lot de réactions et en supprime d'autres, d'un bloc | `MergeReactionsService` |
| `getAllByContentIds` | Toutes les réactions de plusieurs contenus, en une requête | `MergeReactionsService`, `BuildExchangeBundleUsecase` |
| `getAllByContentId` | Les réactions d'un contenu | `GetContentReactionsUsecase` |
| `getIdsByAuthor` | Les réactions d'un auteur sur des contenus donnés | `ImportExchangeBundleUsecase` |
| `countByContentId` | Le nombre de réactions d'un contenu, sans les lire | `CountContentReactionsUsecase` |

**Pourquoi `addReplacing` est atomique.** Remplacer la réaction d'un auteur et écarter celles qui dépassent le plafond
d'un contenu doivent se faire ensemble. Interrompu entre les deux, un contenu garderait deux réactions du même auteur,
ou dépasserait son plafond. `MergeReactionsService` lit donc tout le lot en une requête (`getAllByContentIds`), fusionne
en mémoire, puis écrit tout en un appel. `SaveReactionUsecase` et `ImportExchangeBundleUsecase` passent par ce service.

Dans l'implémentation, les suppressions passent **avant** les insertions, dans le même `batch` : une réaction
enregistrée peut reprendre l'identifiant d'une réaction supprimée. Les insertions sont des `insertAllOnConflictUpdate`.

`getIdsByAuthor` sert à l'import. Une réaction de l'utilisateur, relayée par un pair puis revenue, ne doit pas être
réimportée : elle remplacerait l'originale sous un autre auteur, et l'utilisateur ne la retrouverait plus comme la
sienne. L'import lit donc d'abord les réactions de l'auteur `local` sur les contenus concernés.

**Mapper.** `ReactionDriftMapper` borne les vitesses à la relecture (`clamp` entre les minimums et maximums de
`signature.config.dart`) : une valeur hors bornes figerait ou ferait planter l'animation. Une bulle nulle, stockée avant
que la bulle soit obligatoire, est relue vide.

**Constantes** (`reaction.config.dart`) : `maxReactionBubbleLength` (250 caractères) et `maxReactionsPerContent` (200).
Le plafond existe parce que rien n'empêche un pair de fabriquer des milliers de réactions sous des auteurs inventés.

## `CommentRepository`

Fichiers :
[`comment.repository.dart`](../../lib/infra/resources/content/comment/comment.repository.dart),
[`comment.repository.drift.dart`](../../lib/infra/resources/content/comment/comment.repository.drift.dart).

Un commentaire n'est jamais modifié : ni `update`, ni `delete`.

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| --------------------- | ------------------------------------------------------------ | ---------------------------- |
| `addOneKeepingLatest` | Enregistre un commentaire, puis ne garde que les N plus récents du contenu | `SaveCommentUsecase` |
| `getAllByContentId` | Les commentaires d'un contenu | `GetContentCommentsUsecase` |

`addOneKeepingLatest` fait trois choses dans **une** transaction (`_database.transaction`) :

1. Cherche un doublon (même `id`, même contenu). S'il existe, le retourne sans rien écrire : un commentaire reçu deux
   fois n'est enregistré qu'une fois.
2. Insère le commentaire (`insertOnConflictUpdate`).
3. Supprime en une requête les commentaires du contenu absents des N plus récents, sans les relire :

```dart
final keptIds = _database.selectOnly(comments)
  ..addColumns([comments.id])
  ..where(comments.contentId.equals(entity.contentId))
  ..orderBy([OrderingTerm.desc(comments.createdAt), OrderingTerm.asc(comments.id)])
  ..limit(maxPerContent);
final overflow = _database.delete(comments)
  ..where((table) => table.contentId.equals(entity.contentId) & table.id.isNotInQuery(keptIds));
```

Le nouveau commentaire peut lui-même être écarté s'il est plus ancien que tous les autres.

**Constantes** (`comment.config.dart`) : `maxCommentLength` (500) et `maxCommentsPerContent` (100).

Aujourd'hui, aucun écran n'appelle les use cases de commentaires : la table et le repository sont prêts, mais rien ne
les affiche.

## `SeenContentRepository`

Fichiers :
[`seen_content.repository.dart`](../../lib/infra/resources/content/seen_content/seen_content.repository.dart),
[`seen_content.repository.drift.dart`](../../lib/infra/resources/content/seen_content/seen_content.repository.drift.dart).

La mémoire des contenus déjà reçus **ou supprimés**. Sans elle, un contenu supprimé serait retéléchargé au prochain pair
qui le propose, en boucle. Seuls les identifiants sont gardés, et seulement un temps.

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ------------------ | ----------------------------------------------------------- | ------------------------------------------------- |
| `addMany` | Note des contenus comme vus. Une trace existante repart de zéro | `ImportExchangeBundleUsecase` |
| `getSeenAmong` | Parmi des identifiants, ceux déjà vus | `SelectFromExchangeOfferUsecase`, `ImportExchangeBundleUsecase` |
| `deleteSeenBefore` | Oublie les traces plus anciennes qu'une date | `ImportExchangeBundleUsecase` |

- La rétention est de 30 jours (`seenContentRetention`, dans
  [`import_exchange_bundle.config.dart`](../../lib/logic/usecases/exchange/import_exchange_bundle/import_exchange_bundle.config.dart)).
  La purge a lieu au début de chaque import, servie par l'index `seen_contents_created_at`.
- `addMany` est un `insertAllOnConflictUpdate` : une trace déjà présente voit sa date, et donc sa rétention, repartir de
  zéro.
- Les suppressions écrivent aussi dans cette table, mais via `ContentRepository.deleteManyAsSeen`, dans la transaction
  de suppression. C'est pour ça que `SeenContentDriftMapper` est un fichier séparé : deux repositories l'utilisent.

## `ViewedContentRepository`

Fichiers :
[`viewed_content.repository.dart`](../../lib/infra/resources/content/viewed_content/viewed_content.repository.dart),
[`viewed_content.repository.drift.dart`](../../lib/infra/resources/content/viewed_content/viewed_content.repository.drift.dart).

À ne pas confondre avec `SeenContentRepository` : celui-ci retient ce que l'**utilisateur** a eu à l'écran, pas ce que
le téléphone a reçu.

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| -------- | ------------------------------------------------------- | ---------------------------- |
| `addOne` | Note qu'un contenu est passé à l'écran. Sans effet s'il est déjà noté | `MarkContentViewedUsecase` |

C'est la seule écriture en `InsertMode.insertOrIgnore` du projet. La **première** vue est gardée : la remplacer par une
vue plus récente ferait repasser le contenu dans le groupe des non lus d'un fil en cours de lecture. Ce n'est pas un
`REPLACE` : une ligne existante n'est ni supprimée ni réécrite.

La lecture de cette table ne passe pas par ce repository : elle est jointe par `ContentRepository` pour remplir
`ContentDetailed.isViewed`.

## `StorageRepository`

Fichiers :
[`storage.repository.dart`](../../lib/infra/resources/content/storage/storage.repository.dart),
[`storage.repository.drift.dart`](../../lib/infra/resources/content/storage/storage.repository.drift.dart).

Il garde la configuration du stockage (ligne unique de `storage_settings`) et mesure le poids réel de la base. Le poids
utilisé n'est **jamais** stocké : il est relu sur le fichier, ce qui le garde juste quoi qu'il arrive.

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| -------------------- | ------------------------------------------------------- | -------------------------------------------------- |
| `get` | La configuration, ou `null` si jamais enregistrée | `GetStorageUsecase`, `SaveStorageLimitUsecase`, `EnforceStorageLimitUsecase` |
| `save` | Remplace la configuration | `GetStorageUsecase`, `SaveStorageLimitUsecase` |
| `getUsedSizeInBytes` | Le poids réel de la base (`AppDatabase.usedSizeInBytes`) | `EnforceStorageLimitUsecase` |
| `releaseFreePages` | Rend la place libérée au système (`incremental_vacuum`) | `EnforceStorageLimitUsecase`, `ClearContentsUsecase` |

`EnforceStorageLimitUsecase` montre pourquoi le poids est mesuré et pas calculé. Il boucle : mesure, supprime un paquet
de contenus à faible score de survie, libère les pages, remesure. Il s'arrête quand la base repasse sous la limite.

```dart
var usedBytes = await _storageRepository.getUsedSizeInBytes();
for (var round = 0; round < maxStorageCleanupRounds && usedBytes > limit; round++) {
  final candidates = await _contentRepository.getReceivedSummariesBySurvival(storageCleanupBatchSize);
  // ... DeleteContentsService sur les candidats
  await _storageRepository.releaseFreePages();
  usedBytes = await _storageRepository.getUsedSizeInBytes();
}
```

**Constantes** (`storage.config.dart`) : `defaultMaxStorageSizeInBytes` (100 Mo), `storageLimitPresetsInBytes` (50, 100,
250 Mo), `minStorageLimitInMegabytes` (1), `maxStorageLimitInMegabytes` (1000), `defaultStorage`.

## `TrustSettingsRepository`

Fichiers :
[`trust_settings.repository.dart`](../../lib/infra/resources/content/trust_settings/trust_settings.repository.dart),
[`trust_settings.repository.drift.dart`](../../lib/infra/resources/content/trust_settings/trust_settings.repository.drift.dart).

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ------- | ---------------------------------------------------- | -------------------------------------------------------- |
| `get` | Les réglages, ou `null` si l'utilisateur n'a rien modifié | `GetTrustSettingsUsecase`, `DeleteUntrustedContentsUsecase` |
| `save` | Remplace les réglages | `SaveTrustSettingsUsecase` |
| `clear` | Supprime la ligne, pour revenir aux réglages par défaut | `SaveTrustSettingsUsecase` |

`clear` existe pour qu'un retour aux défauts suive les défauts **futurs** : tant que la ligne est absente, l'app utilise
`defaultTrustSettings` (`trust_settings.config.dart`), même si cette liste change dans une nouvelle version.

**Mapper.** Les règles de domaine sont stockées sous leur forme saisie (`imgur.com`, `*.imgur.com`), en quatre listes
JSON. À la lecture, chaque motif est réanalysé par `DomainRule.parse`, et une règle devenue invalide est ignorée. On ne
fait pas confiance à un ancien format.

## `DrawingDraftRepository`

Fichiers :
[`drawing_draft.repository.dart`](../../lib/infra/resources/content/drawing/drawing_draft.repository.dart),
[`drawing_draft.repository.drift.dart`](../../lib/infra/resources/content/drawing/drawing_draft.repository.drift.dart).

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ------- | ------------------------------------------- | ---------------------------- |
| `get` | Le brouillon, ou `null` s'il n'y en a pas | `GetDrawingDraftUsecase` |
| `save` | Remplace le brouillon | `SaveDrawingDraftUsecase` |
| `clear` | Efface le brouillon | `SaveDrawingDraftUsecase` |

Le brouillon est stocké dans un seul blob, encodé par `DrawingBinaryCodec`, tel qu'il serait transmis à un pair. Aucune
colonne à maintenir pour chaque champ du dessin, et seulement quelques kilo-octets à réécrire à chaque trait. Des octets
illisibles lèvent une `DataException`.

Ce repository n'a pas de mapper : la conversion tient en un appel au codec.
