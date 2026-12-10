# Scope `feed` : le fil et la recherche

Ce scope décide **dans quel ordre** les contenus sont présentés : le fil d'accueil, les résultats de recherche, les
suggestions de flairs. Il ne crée ni ne supprime aucun contenu. Le classement repose sur le `displayScore`, recalculé
par `RecalculateDisplayScoresUsecase`. Les tris, filtres et paginations sont faits en SQL par le repository : voir
[`../repositories/`](../repositories/).

Dossier : [`lib/logic/usecases/feed/`](../../lib/logic/usecases/feed/).

| Use case | En une ligne | Appelé par |
| -------------------------------- | ------------------------------------------------------ | ---------------------------- |
| `GetHomeFeedUsecase` | Une page du fil, les nouveautés en tête | `HomeFeedNotifier` |
| `MarkContentViewedUsecase` | Noter qu'un contenu est passé à l'écran | `HomeFeedNotifier` |
| `RecalculateDisplayScoresUsecase` | Faire vieillir le score d'affichage | `PassiveExchangeNotifier` |
| `GetFilteredContentsUsecase` | Recherche libre sur titre et flair | `SearchResultsNotifier` |
| `GetContentsByFlairUsecase` | Les contenus d'un flair exact | `SearchResultsNotifier` |
| `GetContentsBySignaturesUsecase` | Les contenus d'une ou plusieurs signatures | `SearchResultsNotifier` |
| `GetFlairSuggestionsUsecase` | Autocomplétion des flairs | `SearchSuggestionsNotifier` |

Toutes les listes paginées rendent un `CursorPage<ContentDetailed>` de `contentPageSize` (30) contenus, avec un
curseur opaque pour la page suivante (`after`).

## Le fil d'accueil

```mermaid
sequenceDiagram
  participant W as HomeFeed (widget)
  participant N as HomeFeedNotifier
  participant G as GetHomeFeedUsecase
  participant M as MarkContentViewedUsecase
  participant C as ContentRepository
  participant V as ViewedContentRepository

  N->>N: feedStartedAt = maintenant
  N->>G: GetHomeFeedParams(feedStartedAt)
  G->>C: getHomeFeedPage(feedStartedAt, after: null, limit: 30)
  C-->>N: CursorPage (non vus d'abord, puis le reste)
  W->>N: un contenu passe à l'écran
  N->>M: MarkContentViewedParams(contentId)
  M->>V: addOne(ViewedContent)
  W->>N: fin de liste proche (loadMore)
  N->>G: même feedStartedAt, after: nextCursor
  Note over N,C: ce qui a été vu ou reçu entre-temps n'apparaît qu'au rafraîchissement
```

### `GetHomeFeedUsecase`

[`get_home_feed.usecase.dart`](../../lib/logic/usecases/feed/get_home_feed/get_home_feed.usecase.dart)

**Besoin.** Les contenus arrivent au gré des rencontres, sans que l'utilisateur les réclame. Classés par le seul
`displayScore`, ils se perdraient au milieu de ceux qu'il connaît déjà. Le fil met donc en tête les contenus
**nouveaux** (ni à l'utilisateur, ni vus), puis tous les autres ; dans chaque groupe, l'ordre reste celui du
`displayScore`. Les contenus de l'utilisateur ne comptent jamais comme nouveaux : il les a écrits.

**Pourquoi `feedStartedAt` ?** Le fil est lu page par page pendant que des contenus sont vus ou reçus. Si chaque page
voyait l'état du moment, un contenu marqué vu passerait du premier groupe au second et serait affiché deux fois, ou
sauté. Toutes les pages d'une même session sont donc lues « comme à l'instant `feedStartedAt` ». Un rafraîchissement
ouvre une nouvelle session.

| | |
| ------------ | ---------------------------------------------------------------------- |
| Params | `feedStartedAt` (le même pour toute la session), `after` (curseur, `null` pour la première page) |
| Résultat | `CursorPage<ContentDetailed>` |
| Dépendances | `ContentRepository.getHomeFeedPage` |
| Échecs | `invalidData`, `storageError`, `unknown` |

Il ne prend volontairement **aucun filtre** : un futur filtrage choisi par l'utilisateur passera par un use case dédié.

**Appelant.** `HomeFeedNotifier` : `build` (première page), `refresh` (nouvelle session), `loadMore` (page suivante).
Une page arrivée après un `refresh` concurrent est ignorée : elle appartient à l'ancienne session.

### `MarkContentViewedUsecase`

[`mark_content_viewed.usecase.dart`](../../lib/logic/usecases/feed/mark_content_viewed/mark_content_viewed.usecase.dart)

**Besoin.** Sans cette mémoire, un contenu resterait « nouveau » pour toujours, et les mêmes occuperaient le haut du
fil indéfiniment.

| | |
| ------------ | --------------------------------------------------- |
| Params | `contentId` |
| Résultat | `void` |
| Dépendances | `ViewedContentRepository.addOne` |
| Échecs | `storageError`, `unknown` |
| Appelant | `HomeFeedNotifier.markViewed`, branché sur `onContentViewed` du widget `HomeFeed` |

Ne confonds pas **vu** (`viewed_contents`, passé à l'écran) et **déjà vu** (`seen_contents`, reçu ou supprimé, qui
sert à l'échange). Le premier part avec son contenu par cascade ; le second lui survit 30 jours.

### `RecalculateDisplayScoresUsecase`

[`recalculate_display_scores.usecase.dart`](../../lib/logic/usecases/feed/recalculate_display_scores/recalculate_display_scores.usecase.dart)

**Besoin.** Le fil doit montrer d'abord ce qui est pertinent, pas seulement ce qui est récent. Or la pertinence change
avec le temps : le score doit être recalculé, pas figé à la création.

**La formule**, pour chaque contenu reçu :

```text
ageScore     = 0.5 ^ (âge en jours / displayHalfLifeDays de sa provenance)
bounceBonus  = 0.2 × min(bounce, 10) / 10
displayScore = clamp(ageScore + bounceBonus, 0, 1)
```

| Provenance | Demi-vie d'affichage |
| ------------ | ----------------------- |
| `public` | 3 jours |
| `subscribed` | 7 jours |
| `favorited` | 30 jours |
| `owned` | jamais recalculé : reste à `1.0`, en tête du fil |

Le bonus de rebonds est volontairement faible et plafonné : `bounce` vient des pairs et n'est pas vérifiable. Il ne
doit jamais suffire à faire remonter un contenu condamné par son âge. Les demi-vies sont dans
[`content_origin.enum.dart`](../../lib/infra/resources/content/content/content_origin.enum.dart).

| | |
| ------------ | ------------------------------------------------------------------------------------------ |
| Params | `NoParams` |
| Résultat | `void` |
| Dépendances | `ContentRepository.getReceivedScoreSummaries`, `updateDisplayScores` |
| Échecs | `invalidData`, `storageError`, `unknown` |

**Performance.** Il tourne sur toute la base : seules les colonnes de la formule sont lues (`ContentScoreSummary`), et
seuls les scores qui changent sont réécrits, en une écriture.

**Appelant.** `PassiveExchangeNotifier`, après chaque échange (voir [10-exchange.md](10-exchange.md)). Le commentaire
de la classe parle d'un « job périodique », mais aucun job ne l'appelle aujourd'hui.

## La recherche

La page de recherche distingue trois intentions de l'utilisateur, portées par `SearchCriteria` dans
`SearchResultsNotifier` : il a choisi un flair dans les suggestions, une signature dans les suggestions, ou il a
validé sa saisie telle quelle. Chaque intention a son use case. Les trois trient par `displayScore` décroissant,
comme le fil, et lisent page par page.

### `GetFilteredContentsUsecase`

[`get_filtered_contents.usecase.dart`](../../lib/logic/usecases/feed/get_filtered_contents/get_filtered_contents.usecase.dart)

**Besoin.** L'utilisateur a validé sa saisie sans choisir de suggestion : on ne sait pas s'il cherche un titre ou un
flair, le texte est donc comparé aux deux. La **description** est volontairement ignorée : la parcourir sur tout le
stockage coûterait trop cher au téléphone.

| | |
| ------------ | ------------------------------------------------------------- |
| Params | `query`, `after` |
| Résultat | `CursorPage<ContentDetailed>` ; page vide si `query` est vide après `trim` |
| Dépendances | `ContentRepository.getPageMatchingTitleOrFlair` |
| Échecs | `invalidData`, `storageError`, `unknown` |

### `GetContentsByFlairUsecase`

[`get_contents_by_flair.usecase.dart`](../../lib/logic/usecases/feed/get_contents_by_flair/get_contents_by_flair.usecase.dart)

**Besoin.** L'utilisateur a choisi un flair dans l'autocomplétion : son intention est explicite (« montre-moi
`/france` »). On rend uniquement ce flair exact, sans la correspondance approximative de la recherche libre.

| | |
| ------------ | ------------------------------------------------------------------------- |
| Params | `flair` (avec ou sans `/`, normalisé par `toFlair()`), `after` |
| Résultat | `CursorPage<ContentDetailed>` ; page vide si le flair ne se normalise pas |
| Dépendances | `ContentRepository.getPageByFlair` |
| Échecs | `invalidData`, `storageError`, `unknown` |

### `GetContentsBySignaturesUsecase`

[`get_contents_by_signatures.usecase.dart`](../../lib/logic/usecases/feed/get_contents_by_signatures/get_contents_by_signatures.usecase.dart)

**Besoin.** Voir ce qu'une signature a publié. Le use case accepte **plusieurs** identifiants, parce que plusieurs
signatures peuvent porter le même pseudo. Un contenu anonyme porte l'identifiant `anonymous` : il n'apparaît jamais
sous le pseudo de son vrai auteur.

| | |
| ------------ | ------------------------------------------------------------- |
| Params | `signatureIds`, `after` |
| Résultat | `CursorPage<ContentDetailed>` ; page vide si la liste est vide |
| Dépendances | `ContentRepository.getPageBySignatures` |
| Échecs | `invalidData`, `storageError`, `unknown` |

**Appelant.** `SearchResultsNotifier` lui passe aujourd'hui **un seul** identifiant : celui de la signature choisie
dans les suggestions.

### `GetFlairSuggestionsUsecase`

[`get_flair_suggestions.usecase.dart`](../../lib/logic/usecases/feed/get_flair_suggestions/get_flair_suggestions.usecase.dart)

**Besoin.** Le flair est un texte libre : l'utilisateur ne peut pas deviner lesquels existent sur son téléphone. Comme
sur Reddit, on lui suggère pendant la frappe les flairs qui commencent par sa saisie, les plus fournis en premier.

| | |
| ------------ | ---------------------------------------------------------------------------- |
| Params | `input` (saisie brute, `/` facultatif) |
| Résultat | `List<FlairSuggestion>` (`flair`, `contentCount`), au plus `maxFlairSuggestions` (6) |
| Dépendances | `ContentRepository.getFlairsStartingWith` |
| Échecs | `storageError`, `unknown` |

Le repository rend un flair **par contenu** correspondant ; le use case les compte, trie par nombre décroissant puis
par ordre alphabétique (pour que la liste ne saute pas d'une frappe à l'autre), et garde les 6 premiers.
`FlairSuggestion` est un type propre à ce use case : il vit dans `get_flair_suggestions.result.dart`.

**Appelant.** `SearchSuggestionsNotifier`, en parallèle de `GetSignatureSuggestionsUsecase` (voir
[05-signature.md](05-signature.md)).
