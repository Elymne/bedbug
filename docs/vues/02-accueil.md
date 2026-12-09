# L'accueil

Code : `lib/application/screens/home/`, `lib/application/widgets/content_list/`,
`lib/application/widgets/content_tile/`.

Route : `/home`.

## Ce que voit l'utilisateur

- En haut, un faux champ de recherche. Un tap ouvre la vraie page de recherche (`/search`), comme sur Reddit.
- Au milieu, le fil des contenus reçus et publiés. Chaque tuile montre le bedbug de l'auteur, le flair, l'âge, le
  contenu, puis les statistiques (rebonds, réactions) et le premier tag.
- Un contenu jamais vu porte une petite icône. Il est marqué comme vu après une seconde à l'écran.
- En bas, la barre de navigation : Accueil, Créer, Échange, Paramètres. L'icône Échange « fantôme » (tremble avec un
  double rose) tant que l'échange tourne.
- Au défilement vers le bas, la barre de recherche et la barre de navigation sortent de l'écran. Elles reviennent dès
  qu'on remonte.
- Tirer le fil vers le bas le recharge. C'est **la seule façon** de voir les contenus reçus d'un pair : ils arrivent en
  base sans passer par le fil (voir [../exchange/README.md](../exchange/README.md)).
- Fil vide et échange coupé : un conseil invite à activer l'échange, et une flèche qui rebondit désigne l'onglet.

## L'arbre de widgets

```mermaid
flowchart TD
    screen["HomeScreen (statique)"]
    screen --> topBar["HomeCollapsibleBar (haut)"]
    topBar --> searchInput["ContentSearchInput (lecture seule)"]
    screen --> feed["HomeFeed"]
    screen --> bottomBar["HomeCollapsibleBar (bas)"]
    bottomBar --> navBar["HomeNavBar"]
    feed --> list["ContentListView"]
    list --> empty["HomeEmptyFeed"]
    empty --> arrow["HomeExchangeArrow"]
    list --> tracker["ContentViewTracker"]
    tracker --> tile["ContentWidget"]

    topBar -. watch .-> barsNotifier["HomeCollapsibleBarNotifier"]
    bottomBar -. watch .-> barsNotifier
    feed -. watch .-> feedNotifier["HomeFeedNotifier"]
    list -. watch .-> trust["TrustSettingsNotifier (global)"]
    navBar -. watch .-> exchange["PassiveExchangeNotifier (global)"]
    empty -. watch .-> exchange

    feedNotifier --> getHomeFeed["GetHomeFeedUsecase"]
    feedNotifier --> markViewed["MarkContentViewedUsecase"]
    feedNotifier -. listen .-> changes["ReactionCountChangesNotifier (global)"]
```

Chaque flèche pointillée `watch` est le seul état que le widget observe. Le fil qui se recharge ne reconstruit pas les
barres ; les barres qui bougent au scroll ne reconstruisent pas le fil.

## `HomeFeedNotifier`

`AsyncNotifier<HomeFeedState>`, sans `autoDispose` : son état vit aussi longtemps que l'app, et d'autres notifiers
peuvent l'invalider (voir plus bas).

### Son état

| Champ | Rôle |
| ----- | ---- |
| `contents` | Contenus chargés, toutes pages confondues (`List<ContentDetailed>`) |
| `feedStartedAt` | Début de la session de lecture, commun à toutes ses pages |
| `nextCursor` | Curseur de la page suivante, `null` quand le fil est épuisé (`hasMore`) |
| `unviewedContentIds` | Contenus pas encore vus au chargement, qui portent l'icône |
| `isLoadingMore` | Une page suivante est en cours de lecture, la liste reste affichée |
| `loadMoreFailureMessage` | Échec de la page suivante : message et bouton Réessayer en fin de liste |
| `failureMessage` | Échec de la première page |

`isLoadingMore` est la seule exception admise à la règle « pas de champ de chargement dans un état » : `AsyncValue`
couvre le chargement de la première page, pas celui d'une page suivante pendant que la liste reste visible.

### Ses actions

| Méthode | Ce qu'elle fait |
| ------- | --------------- |
| `build` | Ouvre une session de lecture (`feedStartedAt = now`) et lit la première page avec `GetHomeFeedUsecase` |
| `refresh` | `invalidateSelf()` puis attend `future` : la liste actuelle reste affichée pendant le rechargement |
| `loadMore` | Lit la page qui suit `nextCursor`, **dans la même session**, et l'ajoute avec `ContentDetailed.appendPage` |
| `markViewed` | Appelle `MarkContentViewedUsecase`, sans changer l'état |

### Pourquoi une « session de lecture »

L'ordre du fil dépend de ce qui a été vu et reçu. Si une page suivante était calculée sur un état plus récent que la
première, des contenus pourraient sauter ou apparaître deux fois. `feedStartedAt` fige le point de départ : toutes les
pages d'une session sont calculées par rapport à lui. Un rechargement ouvre une nouvelle session.

`loadMore` vérifie à son retour que la session n'a pas changé entre-temps :

```dart
// Un rechargement survenu entre-temps a ouvert une autre session : cette page n'en fait pas partie.
if (!ref.mounted || latest == null || state.isLoading || latest.feedStartedAt != current.feedStartedAt) {
  return;
}
```

### Pourquoi `markViewed` ne change pas l'état

Le contenu garde son icône jusqu'au prochain rechargement. Retirer l'icône tout de suite ferait bouger la liste sous les
yeux de l'utilisateur. Les contenus de l'utilisateur lui-même ne sont jamais signalés comme nouveaux.

### Le nombre de réactions

Le fil écoute `ReactionCountChangesNotifier` dans son `build`. Quand l'utilisateur réagit depuis la page de détail, le
nombre est corrigé sur le seul contenu concerné, sans relire le fil. Le notifier retient combien d'entrées du journal il
a déjà appliquées (`_appliedReactionChangeCount`). Voir [11-notifiers-globaux.md](11-notifiers-globaux.md).

### Qui recharge le fil depuis ailleurs

Plusieurs actions invalident `homeFeedNotifierProvider` pour que le fil reflète ce qui vient de changer :

| Qui | Quand |
| --- | ----- |
| `CreatePublishingNotifier` | Un contenu vient d'être publié |
| `DeleteContentButtonNotifier` | Un contenu vient d'être supprimé |
| `TrustSettingsNotifier` | Un changement de domaines a supprimé des contenus |
| `StorageSectionNotifier` | Une limite de stockage plus basse a supprimé des contenus |

Un échange réussi, lui, **ne recharge pas** le fil : l'utilisateur tire vers le bas pour voir les nouveautés.

## `HomeCollapsibleBarNotifier`

`Notifier<double>` : la distance (0 à 200 px) dont les barres sont sorties de l'écran. C'est un état d'interface pur.

`HomeFeed` écoute les `ScrollUpdateNotification` de sa liste et appelle `applyScrollDelta(delta)`. Seul le scroll
vertical de la liste elle-même compte (`notification.depth == 0`) : un carrousel de médias imbriqué ne fait pas bouger
les barres.

Chaque `HomeCollapsibleBar` clippe sa propre hauteur avec la même distance, bornée à sa hauteur. Son contenu (`child`)
est construit une fois et ne se reconstruit pas au scroll : seul le cadre change.

Pourquoi un notifier séparé du fil ? Il change à chaque pixel. Dans `HomeFeedNotifier`, il ferait reconstruire toute la
liste à chaque pixel.

## `ContentListView` : la liste partagée

Le fil, les résultats de recherche et la page d'une signature affichent tous leurs contenus avec `ContentListView`
(`lib/application/widgets/content_list/`). Chaque écran fournit son état vide.

Ce qu'elle fait :

- **Filtre** les contenus que les réglages de confiance cachent (`TrustSettings.isContentHidden`). Les contenus de
  l'utilisateur restent toujours visibles. Tant que les réglages ne sont pas chargés, les réglages par défaut, les plus
  prudents, s'appliquent.
- **Pagine** : quand un des 5 derniers éléments (`contentListLoadMoreThreshold`) est construit, elle demande la suite
  après la frame en cours (un notifier ne peut pas changer d'état pendant un build). Après un échec, seul le bouton
  Réessayer relance la lecture, pour ne pas boucler.
- **Rafraîchit** avec un `RefreshIndicator` si `onRefresh` est fourni, même quand la liste est vide ou trop courte pour
  défiler : c'est sur un accueil vide qu'arrivent les premiers contenus.
- **Ouvre** le détail au tap : `context.push(contentDetailPath, extra: content)`.
- **Suit la lecture** avec `ContentViewTracker` pour les contenus non vus : un contenu compte comme vu après 1 seconde
  avec au moins la moitié de lui (ou de la liste, s'il est plus grand qu'elle) à l'écran. Sans ce délai, un défilement
  rapide marquerait comme vu ce que personne n'a regardé.

`ContentWidget` (`widgets/content_tile/`) choisit la tuile selon le type : `TextContentWidget`, `LinkContentWidget`,
`MediaContentWidget`, `DrawingContentWidget`. L'auteur et le nombre de réactions viennent du `ContentDetailed` lu par la
liste : une tuile ne fait aucune lecture en base.

## L'état vide et la flèche

`HomeEmptyFeed` observe `PassiveExchangeNotifier`. Tant que l'échange est coupé, il ajoute un conseil et une flèche
(`HomeExchangeArrow`) au-dessus de l'onglet Échange.

Pourquoi ? Les contenus n'arrivent que des téléphones croisés. Un accueil vide sans explication ne dit pas à
l'utilisateur qu'il doit activer l'échange. Le mouvement de la flèche attire l'œil là où un texte seul passerait
inaperçu.

La flèche se place avec la même grille que la barre de navigation : une rangée de `homeNavItemCount` cases de même
largeur, la flèche dans la case `homeExchangeNavIndex`. Elle tombe pile au-dessus de l'icône, dans les deux sens de
lecture.

## Constantes

`home.config.dart` :

| Constante | Valeur | Rôle |
| --------- | ------ | ---- |
| `homeSearchBarHeight` | 84 | Hauteur de la barre de recherche, padding compris |
| `homeNavItemCount` | 4 | Nombre d'onglets, partagé avec la grille de la flèche |
| `homeExchangeNavIndex` | 2 | Position de l'onglet Échange |

## Pour aller plus loin

- La lecture du fil et son ordre : [../usecases/](../usecases/) (`GetHomeFeedUsecase`).
- `ContentDetailed` et la pagination par curseur : [../entites/](../entites/) et [../repositories/](../repositories/).
- La confiance des médias : [12-widgets-partages.md](12-widgets-partages.md#médias-distants).
