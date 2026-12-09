# La recherche

Code : `lib/application/screens/search/`, `lib/application/screens/search_results/`,
`lib/application/notifiers/search_results.notifier.dart`.

Routes : `/search`, `/search/results?flair=…`, `/search/results?q=…`.

## Ce que voit l'utilisateur

Sur l'accueil, le champ de recherche est un leurre en lecture seule. Un tap ouvre `/search`, où le même champ est
reposé à l'identique en haut d'un écran sombre, clavier ouvert. C'est le modèle de Reddit : la page de recherche a toute
la place pour ses suggestions, et l'accueil n'est pas encombré.

Pendant la frappe, deux familles de suggestions apparaissent sous le champ :

1. les **flairs** existants qui correspondent, avec leur nombre de contenus (`f/france · 12 contenus`) ;
2. les **signatures** connues dont le pseudo commence par la saisie, avec leur bedbug figé.

Trois sorties :

| Geste | Destination |
| ----- | ----------- |
| Tap sur un flair | `/search/results?flair=<flair>` : les contenus de ce flair exact |
| Tap sur une signature | `/signatures/<id>` : la page de la signature, voir [08-signature.md](08-signature.md) |
| Valider la saisie au clavier | `/search/results?q=<saisie>` : recherche globale sur le titre et le flair |

Le retour depuis les résultats ramène à la page de recherche, saisie conservée.

## L'arbre de widgets

```mermaid
flowchart TD
    search["SearchScreen (statique)"]
    search --> input["ContentSearchInput"]
    search --> suggestions["SearchSuggestions"]
    suggestions --> flairTile["FlairSuggestionTile"]
    suggestions --> sigTile["SignatureSuggestionTile"]
    input -. "read: search(text)" .-> suggNotifier["SearchSuggestionsNotifier"]
    suggestions -. watch .-> suggNotifier
    suggNotifier --> flairUc["GetFlairSuggestionsUsecase"]
    suggNotifier --> sigUc["GetSignatureSuggestionsUsecase"]

    results["SearchResultsScreen (statique)"]
    results --> header["SearchResultsHeader"]
    results --> list["SearchResultsList"]
    list --> contentList["ContentListView"]
    header -. "watch (critère signature)" .-> author["ContentAuthorNotifier (global)"]
    list -. watch .-> resultsNotifier["SearchResultsNotifier(criteria) (global)"]
    resultsNotifier --> byFlair["GetContentsByFlairUsecase"]
    resultsNotifier --> bySig["GetContentsBySignaturesUsecase"]
    resultsNotifier --> filtered["GetFilteredContentsUsecase"]
    resultsNotifier -. listen .-> changes["ReactionCountChangesNotifier"]
```

## `SearchSuggestionsNotifier`

`AsyncNotifier<SearchSuggestionsState>` `autoDispose` : les suggestions repartent de zéro à chaque ouverture.

`search(input)` lance les deux use cases **en parallèle**, puis remplace l'état. Trois choix :

- **Pas de `AsyncLoading`** pendant le calcul : les suggestions précédentes restent affichées, pour éviter un
  clignotement à chaque frappe.
- **Réponse périmée ignorée** : `_latestInput` retient la dernière saisie, et une réponse qui arrive pour une saisie
  dépassée est jetée. Sans cela, une réponse lente pourrait écraser une réponse plus récente.
- **Échec silencieux** : une recherche ratée laisse simplement sa liste vide. Elle n'empêche pas de chercher.

`SearchScreen` ne fait qu'appeler `ref.read(...notifier).search(text)` dans `onChanged` : seule la liste des
suggestions se reconstruit à chaque frappe, pas le champ.

## `SearchResultsNotifier` et `SearchCriteria`

`AsyncNotifierProvider.autoDispose.family`, indexé par un `SearchCriteria`. C'est un notifier **global**, parce qu'il
sert deux écrans : la page de résultats, et la liste des contenus de la page d'une signature.

`SearchCriteria` est une classe scellée à trois cas, avec égalité par valeur (elle sert de clé au provider) :

| Critère | Use case | Ouvert par |
| ------- | -------- | ---------- |
| `FlairSearchCriteria(flair)` | `GetContentsByFlairUsecase` | Tap sur un flair suggéré |
| `QuerySearchCriteria(query)` | `GetFilteredContentsUsecase` | Saisie validée |
| `SignatureSearchCriteria(signatureId)` | `GetContentsBySignaturesUsecase` | Page d'une signature |

Le `switch` sur le critère est exhaustif : le compilateur signale tout nouveau cas oublié.

Son état (`SearchResultsState`) a la même forme que celui du fil d'accueil : `contents`, `nextCursor`, `isLoadingMore`,
`loadMoreFailureMessage`, `failureMessage`. `loadMore` lit la page suivante par curseur et l'ajoute avec
`ContentDetailed.appendPage`. Comme le fil, il écoute `ReactionCountChangesNotifier` pour corriger le nombre de
réactions sans relire. Voir [02-accueil.md](02-accueil.md#homefeednotifier) et
[11-notifiers-globaux.md](11-notifiers-globaux.md).

## L'en-tête des résultats

`SearchResultsHeader` décrit la recherche dans un `AppPageHeader` :

| Critère | Titre |
| ------- | ----- |
| Flair | `f/<flair>` |
| Saisie | Traduction de `searchResultsQueryTitle(query)` |
| Signature | `s/<pseudo>`, une fois le profil chargé par `ContentAuthorNotifier` |

Seul le cas signature observe un état ; le temps de le charger, le titre se contente du préfixe. Le critère signature
n'est jamais ouvert par cette page aujourd'hui (une signature ouvre sa propre page), mais il reste géré pour que le
`switch` soit exhaustif.

## La liste

`SearchResultsList` délègue tout à `ContentListView` (filtrage par confiance, pagination, ouverture du détail). Elle ne
fournit ni `onRefresh` ni suivi des contenus vus : ce sont des fonctions du fil d'accueil. Voir
[02-accueil.md](02-accueil.md#contentlistview--la-liste-partagée).

## Le champ de recherche

`ContentSearchInput` (`widgets/fields/`) est partagé par l'accueil (`isReadOnly: true`, `onTap`) et la recherche
(`autofocus: true`, `isDark: true`). Il porte son propre `_FocusNotifier`, un `ChangeNotifier` local pour l'état de
focus.

## Pour aller plus loin

- Les use cases de recherche et de suggestion : [../usecases/](../usecases/).
- Les requêtes SQL et la pagination par curseur : [../repositories/](../repositories/).
