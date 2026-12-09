# Ajouter un écran, pas à pas

Ce guide suit un exemple : une page « Mes favoris » qui liste des contenus, avec un bouton pour vider la liste. Les noms
sont inventés ; les règles et les fichiers à toucher sont réels. Les conventions complètes sont dans
[../../CLAUDE.md](../../CLAUDE.md).

## 0. Avant d'écrire une ligne

- **Le use case existe-t-il ?** Un écran n'appelle que des use cases. S'il en manque un, il s'écrit d'abord, dans
  `lib/logic/usecases/<scope>/<nom>/`. Voir [../usecases/](../usecases/).
- **Le widget existe-t-il ?** Parcours [12-widgets-partages.md](12-widgets-partages.md) : une liste de contenus, c'est
  `ContentListView` ; un en-tête, `AppPageHeader` ; une confirmation, `TrustConfirmDialog`.
- **Le notifier existe-t-il ?** Si l'état est déjà porté par un notifier global (les réglages de confiance, la signature
  locale…), on l'observe, on ne le duplique pas.

## 1. Le dossier de l'écran

```text
lib/application/screens/favorites/
  favorites.screen.dart
  favorites.config.dart                 seulement s'il y a des constantes publiques
  favorites_list/
    favorites_list.widget.dart
    favorites_list.notifier.dart
  favorites_clear_button/
    favorites_clear_button.widget.dart  observe le même notifier ? voir l'étape 3
```

Un dossier par widget qui a un état ou une logique. Un widget d'affichage pur peut rester une fonction privée qui
retourne un widget, dans le fichier qui l'utilise.

## 2. L'écran, statique

L'écran ne fait que poser des widgets. Pas de `ref.watch`.

```dart
/// Page des contenus mis en favoris.
///
/// Page statique : la liste observe elle-même les favoris.
class FavoritesScreen extends ConsumerWidget {
  /// Crée un [FavoritesScreen].
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPageHeader(title: context.loc.favoritesTitle, onBack: context.pop),
            const Expanded(child: FavoritesList()),
          ],
        ),
      ),
    );
  }
}
```

C'est le même squelette que `ExchangeLogsScreen` ou `SearchResultsScreen`.

## 3. Le notifier

Ordre du fichier : provider, notifier, classe d'état.

```dart
/// Provider du [FavoritesListNotifier].
///
/// `autoDispose` : la liste est relue à chaque ouverture de la page.
final favoritesListNotifierProvider =
    AsyncNotifierProvider.autoDispose<FavoritesListNotifier, FavoritesListState>(FavoritesListNotifier.new);

/// Notifier chargeant les contenus mis en favoris.
class FavoritesListNotifier extends AsyncNotifier<FavoritesListState> {
  /// Cas d'usage de lecture des favoris.
  late final _getFavoritesUsecase = ref.read(getFavoritesUsecaseProvider);

  @override
  Future<FavoritesListState> build() async {
    final result = await _getFavoritesUsecase(const NoParams());
    return result.fold(
      onFailure: (GetFavoritesFailure failure) {
        final message = switch (failure) {
          GetFavoritesFailure.storageError => ref.l10n.homeGetContentsStorageError,
          GetFavoritesFailure.unknown => ref.l10n.homeGetContentsUnknown,
        };
        return FavoritesListState(contents: const [], failureMessage: message);
      },
      onSuccess: (List<ContentDetailed> contents) => FavoritesListState(contents: contents),
    );
  }
}
```

Les choix à faire :

| Question | Réponse |
| -------- | ------- |
| `AsyncNotifier` ou `Notifier` ? | `AsyncNotifier` dès qu'il appelle un use case. Pas de champ `isLoading` : `AsyncValue` l'a déjà |
| `autoDispose` ? | Oui, sauf si l'état doit survivre à la page (un fil qui garde sa position) ou si un autre notifier l'alimente |
| L'état d'erreur ? | Un `failureMessage` déjà traduit, via `ref.l10n`, dans un état qui étend `NotifierState` |
| Une liste paginée ? | Ajouter `nextCursor`, `isLoadingMore`, `loadMoreFailureMessage` comme `HomeFeedState` |
| Une action ponctuelle (vider) ? | Une méthode qui retourne `null` ou le message ; l'appelant affiche la snackbar |
| Les dépendances ? | `late final _xUsecase = ref.read(xUsecaseProvider);`, jamais `ref.watch` |

Si le bouton « Vider » et la liste observent tous deux ce notifier, c'est permis : chacun n'observe qu'**un** notifier.
Le notifier reste alors dans le dossier de la liste s'il ne sert qu'à cet écran. S'il est observé par des widgets de
plusieurs écrans, il devient global : `application/notifiers/`, nommé d'après ce qu'il porte. Voir
[README.md](README.md#3-où-vit-un-notifier).

Si l'action « vider » a son propre chargement (griser le bouton), elle mérite son propre notifier `AsyncNotifier<void>`,
comme `DeleteContentButtonNotifier` : la liste ne repasse pas en chargement pendant l'action.

## 4. Le widget qui observe

```dart
/// Liste des contenus mis en favoris, ou un message si elle est vide.
///
/// Seul widget de la page à observer les favoris.
class FavoritesList extends ConsumerWidget {
  /// Crée un [FavoritesList].
  const FavoritesList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favoritesListNotifierWatcher = ref.watch(favoritesListNotifierProvider);
    final l10n = context.loc;

    return favoritesListNotifierWatcher.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(child: Text(l10n.homeGetContentsUnknown)),
      data: (state) {
        return ContentListView(
          contents: state.contents,
          emptyChild: Center(child: Text(state.failureMessage ?? l10n.favoritesEmpty)),
        );
      },
    );
  }
}
```

Points de contrôle :

- toujours `ConsumerWidget` ou `ConsumerStatefulWidget`, et un `State` privé nommé `_State` ;
- la variable d'un `ref.watch` d'`AsyncNotifier` finit par `Watcher` ;
- jamais `ref.read` stocké dans une variable du `build` : `ref.read(provider.notifier).action()` directement ;
- dans un `ref.listen`, commencer par `if (next.isLoading) return;` ;
- pas de `setState`, pas de `TextEditingController` : un formulaire passe par `reactive_forms` (voir l'étape 6).

## 5. La route

Dans `lib/application/router/app_router.dart` :

1. Déclarer le chemin, documenté, avec les autres, avant le provider :

   ```dart
   /// Chemin vers la page des contenus mis en favoris.
   const String favoritesPath = '/favorites';
   ```

2. Ajouter la route avec `pageBuilder` et `_fadePage` :

   ```dart
   GoRoute(path: favoritesPath, pageBuilder: (context, state) => _fadePage(const FavoritesScreen())),
   ```

3. Choisir comment l'ouvrir : `context.push(favoritesPath)` dans presque tous les cas (voir
   [01-navigation.md](01-navigation.md#push-go-ou-pushreplacement)).

Pour une page de réglage, pas de nouvel écran : écrire le widget de la section, et l'ajouter avec
`_settingsSectionRoute` sous `/settings`, plus une `SettingsMenuTile` dans `SettingsScreen`. Voir
[09-parametres.md](09-parametres.md).

Pour une page qui renvoie une valeur, la fermer avec `context.pop(valeur)`, et penser au retour système avec un
`PopScope` si la valeur doit aussi être renvoyée par le geste. Voir [10-pages-de-choix.md](10-pages-de-choix.md).

## 6. Un formulaire ?

| Le formulaire est… | Il vit dans… | Exemple |
| ------------------ | ------------ | ------- |
| affiché par un seul widget | le `State` de ce widget, contrôles en `late final`, `dispose()` du `FormGroup` | `ReactionComposerSheet`, `TagPickerScreen` |
| partagé par plusieurs widgets | le notifier qui le gère, contrôles publics créés dans `build()`, `ref.onDispose(form.dispose)` | `CreateFormNotifier` |

Dans les deux cas : un `FormControl<T>` typé par champ, des validators de `application/validators/`, `form.valid`
vérifié avant l'envoi (sinon `markAllAsTouched()`), et chaque champ texte enveloppé dans `AppFieldFocusPulse`. Voir
[13-design-system.md](13-design-system.md#validators).

## 7. Les textes

Chaque texte visible passe par les ARB : clé `favoritesTitle`, `favoritesEmpty`… dans `app_fr.arb` avec sa
`description`, traduite dans les quatre autres fichiers, puis `flutter gen-l10n`. Voir
[13-design-system.md](13-design-system.md#localisation).

## 8. Couleurs, icônes, constantes

- Une couleur : `AppColors`, en l'y ajoutant si besoin.
- Une icône : `AppIcon(AppIcons.x)`, et un nouveau SVG si besoin (voir
  [13-design-system.md](13-design-system.md#ajouter-une-icône)).
- Une constante publique : `favorites.config.dart`. Une constante privée (`_kSomething`) reste dans le fichier qui
  l'utilise.

## 9. Garder les autres écrans à jour

Si une action de la nouvelle page change des données affichées ailleurs, il faut le dire aux notifiers concernés :

| Situation | Outil | Exemple |
| --------- | ----- | ------- |
| Une liste doit se relire entièrement | `ref.invalidate(xNotifierProvider)` | Publier invalide le fil et « Mes posts » |
| Un détail change sur une liste qui doit garder sa position | Un `*ChangesNotifier` | Le nombre de réactions, voir [11-notifiers-globaux.md](11-notifiers-globaux.md) |
| Un réglage partagé change | Le notifier global du réglage | `TrustSettingsNotifier` |

## 10. Les tests

Les tests de widgets sont dans `test/widget/` (`home_screen_test.dart`, `create_screen_test.dart`,
`exchange_screen_test.dart`…). La base de données de test est en mémoire, via les helpers de `test/helpers/`. Un nouvel
écran mérite au moins un test qui l'affiche et vérifie son état vide et son état chargé.

## Récapitulatif

```mermaid
flowchart LR
    usecase["Use case (logic/)"] --> notifier["Notifier (à côté du widget)"]
    notifier --> widget["Widget qui observe"]
    widget --> screen["Écran statique"]
    screen --> route["Route (app_router.dart)"]
    arb["Clés ARB + gen-l10n"] --> widget
    arb --> notifier
```
