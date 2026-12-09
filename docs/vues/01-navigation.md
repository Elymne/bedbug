# Navigation et démarrage

Code : `lib/main.dart`, `lib/application/app_root.widget.dart`, `lib/application/router/`,
`lib/application/screens/splash/`.

## Le démarrage, de `main` au premier écran

```mermaid
sequenceDiagram
    participant Main as main()
    participant Container as ProviderContainer
    participant Exchange as PassiveExchangeNotifier
    participant Root as AppRoot
    participant Splash as SplashNotifier

    Main->>Main: AppConfig.init(), barre d'état opaque
    Main->>Container: crée le conteneur
    Main->>Exchange: container.read(passiveExchangeNotifierProvider)
    Exchange-->>Exchange: relance l'échange si l'utilisateur l'avait activé
    Main->>Root: runApp(UncontrolledProviderScope)
    Root->>Root: MaterialApp.router (thème, langue, router)
    Root->>Splash: route initiale /splash
    Splash-->>Root: isSignatureMissing
    Root->>Root: go(/signature-setup) ou go(/home)
```

### `main.dart`

1. `AppConfig.init()` charge le fichier de configuration JSON de l'environnement.
2. `SystemChrome.setSystemUIOverlayStyle(appSystemUiOverlayStyle)` rend la barre d'état opaque, couleur du fond.
3. Un `ProviderContainer` est créé **à la main**, et `passiveExchangeNotifierProvider` y est lu tout de suite.
4. `runApp` reçoit ce conteneur via `UncontrolledProviderScope`.

Pourquoi créer le conteneur avant `runApp` ? Parce que l'échange ne dépend d'aucun écran. Android peut relancer l'app
en arrière-plan pour faire tourner le service d'échange, sans jamais afficher une page. Si le notifier n'était lu que
par l'onglet Échange, rien ne le démarrerait dans ce cas. Voir [../exchange/01-android.md](../exchange/01-android.md).

`main` lève une exception sur toute autre plateforme qu'Android (voir les points ouverts en fin de document).

### `AppRoot`

`AppRoot` construit le `MaterialApp.router` :

- `theme: AppTheme.light` (voir [13-design-system.md](13-design-system.md)) ;
- `locale` vient de `localeNotifierProvider`, observé : changer de langue reconstruit toute l'app, sens de lecture
  compris pour l'arabe ;
- `routerConfig` vient de `routerProvider` ;
- `scaffoldMessengerKey: messengerKey`, une clé globale qui permet d'afficher une snackbar sans `BuildContext`.

Son `builder` recopie les `AppLocalizations` du contexte dans `appLocalizationsProvider` après chaque frame. C'est ce
qui permet à un notifier, qui n'a pas de `BuildContext`, d'écrire `ref.l10n.homeEmptyList`. Voir
[13-design-system.md](13-design-system.md#localisation).

## Le splash

`SplashScreen` affiche le titre animé (`AppTitleText`, lettres qui montent une à une puis tremblent) et le bedbug du
splash (`SplashBedbug`, qui apparaît quand le titre a fini). Il n'observe rien : il **écoute** `splashNotifierProvider`
et navigue quand le chargement est terminé.

```dart
ref.listen(splashNotifierProvider, (previous, next) {
  if (next.isLoading) return;
  if (next.hasValue) context.go(next.requireValue.isSignatureMissing ? signatureSetupPath : homePath);
});
```

`SplashNotifier.build` fait le ménage de démarrage, dans cet ordre :

| Étape | Use case | Pourquoi au démarrage |
| ----- | -------- | --------------------- |
| Lire la signature locale | via `localSignatureNotifierProvider.future` | Savoir s'il faut passer par la création de signature |
| Supprimer les contenus de domaines non classés | `DeleteUntrustedContentsUsecase` | Rattraper une suppression ratée lors d'un changement de réglages |
| Oublier les comptes d'une installation précédente | `ForgetPreviousInstallAccountsUsecase` | Le Keychain iOS survit à une désinstallation |
| Purger les photos orphelines chez l'hébergeur | `PurgeOrphanHostedImagesUsecase`, **sans attendre** | Passe par le réseau : un hébergeur lent ne doit pas bloquer l'app |
| Attendre 4 secondes | — | Laisser l'animation se jouer |

Une lecture de signature **en échec** n'envoie pas sur la création : `isSignatureMissing` n'est vrai que si la
signature est `null` *et* qu'il n'y a pas d'erreur. Envoyer sur la création après une simple erreur de lecture
risquerait d'écraser une signature qui existe bien.

`go` (et non `push`) remplace la pile : le retour système ne ramène jamais au splash.

## Le router

Tout est dans `lib/application/router/app_router.dart` :

- chaque chemin est une `const String` de premier niveau, documentée, avant le provider (`homePath`, `createPath`…) ;
- `routerProvider` est un `Provider<GoRouter>` ;
- chaque route utilise `pageBuilder`, jamais `builder`, et passe par `_fadePage` : un fondu de 400 ms entre les pages ;
- les sous-routes ont un chemin relatif (`'results'` sous `/search`, `'trust'` sous `/settings`) ;
- `errorPageBuilder` affiche `ErrorRoutePage`.

`redirect` retourne toujours `null`, et `_RouterRefreshNotifier` n'écoute rien : ils sont gardés en attente d'un besoin
(une redirection selon un état, par exemple).

### Toutes les routes

| Chemin | Écran | Entrée | Sortie (`pop`) |
| ------ | ----- | ------ | -------------- |
| `/splash` | `SplashScreen` | — | — |
| `/signature-setup` | `SignatureSetupScreen` | — | — |
| `/home` | `HomeScreen` | — | — |
| `/create` | `CreateScreen` | — | — |
| `/exchange` | `ExchangeScreen` | — | — |
| `/settings` | `SettingsScreen` | — | — |
| `/settings/<section>` | `SettingsSectionScreen` + widget de la section | — | — |
| `/settings/exchange-logs` | `ExchangeLogsScreen` | — | — |
| `/avatar-picker` | `AvatarPickerScreen` | — | `List<String>` (frames) |
| `/reaction-picker` | `AvatarPickerScreen(title: …)` | — | `List<String>` (frames) |
| `/select-options` | `SelectOptionsScreen` | `extra: SelectOptionsParams` | valeur choisie |
| `/tag-picker` | `TagPickerScreen` | `extra: List<Tag>` | `List<Tag>` |
| `/search` | `SearchScreen` | — | — |
| `/search/results` | `SearchResultsScreen` | query `flair` ou `q` | — |
| `/signatures/:id` | `SignatureScreen` | `pathParameters['id']` | — |
| `/media-viewer` | `MediaViewerScreen` | `extra: MediaViewerParams` | — |
| `/drawing-format` | `DrawingFormatScreen` | — | `Drawing` vide |
| `/drawing-editor` | `DrawingEditorScreen` | `extra: Drawing?` | `Drawing` validé |
| `/drawing-viewer` | `DrawingViewerScreen` | `extra: DrawingViewerParams` | — |
| `/content-detail` | `*ContentDetailScreen` selon le type | `extra: Content` | — |

Les sections de `/settings` sont `signature`, `language`, `publishing`, `image-hosts`, `trust`, `storage`,
`own-contents`, `exchange-stats` et `debug`. Elles partagent une seule fabrique, `_settingsSectionRoute`, qui enveloppe
le widget de la section dans `SettingsSectionScreen`. Voir [09-parametres.md](09-parametres.md).

### Passer des données à une page

Trois mécanismes, choisis selon la donnée :

| Mécanisme | Quand | Exemple |
| --------- | ----- | ------- |
| Paramètre de chemin | Identifiant stable, lisible dans l'URL | `/signatures/:id`, lu par `state.pathParameters['id']` |
| Paramètre de requête | Critère texte simple | `/search/results?flair=france` |
| `extra` | Objet Dart entier, sans relecture en base | `/content-detail` reçoit le `Content` lui-même |

`/content-detail` reçoit le contenu en `extra` plutôt qu'un identifiant : la page n'a pas à le relire en base. La
fonction `_contentDetailScreenFor` choisit l'écran selon le type concret (`TextContent`, `LinkContent`, `MediaContent`,
`DrawingContent`).

`/search/results` donne la priorité au flair sur la saisie : sa présence signifie que l'utilisateur a choisi une
suggestion précise. Sans aucun des deux, la route affiche `ErrorRoutePage`.

### Récupérer une valeur au retour

Les pages de choix renvoient leur résultat avec `context.pop(valeur)`. L'appelant l'attend avec un `push` typé :

```dart
// lib/application/screens/create/tag_select_box/tag_select_box.widget.dart
final selectedTags = await context.push<List<Tag>>(tagPickerPath, extra: control.value ?? const <Tag>[]);
if (selectedTags == null) {
  return;
}
control.value = selectedTags;
```

`null` veut toujours dire « l'utilisateur est revenu sans choisir » : la valeur en place ne change pas.

### `push`, `go` ou `pushReplacement`

| Méthode | Effet | Utilisé pour |
| ------- | ----- | ------------ |
| `context.go` | Remplace toute la pile | Sortie du splash, fin de la création de signature, retour à l'accueil depuis la page d'erreur |
| `context.push` | Empile la page | Presque tout : le retour système ramène à la page d'avant |
| `context.pushReplacement` | Remplace la page courante | Après publication : la création laisse place au détail du contenu, et le retour ramène à l'accueil |

## Les onglets

La barre de navigation (`HomeNavBar`, qui utilise `AppNavBar`) n'existe que sur l'accueil. Elle a quatre items :
Accueil, Créer, Échange, Paramètres. Ce ne sont pas de vrais onglets : un tap fait un `context.push` de la page.

Pourquoi pas une `ShellRoute` avec des onglets persistants ? Les pages Créer, Échange et Paramètres sont des pages
plein écran avec leur propre bouton de fermeture ou de retour. Empilées au-dessus de l'accueil, le retour système y
ramène naturellement, au lieu de quitter l'app.

La position de l'onglet Échange (`homeExchangeNavIndex = 2`) est une constante de `home.config.dart` : la flèche de
l'accueil vide s'en sert pour se placer pile au-dessus. Voir [02-accueil.md](02-accueil.md).

## La page d'erreur

`ErrorRoutePage` affiche un message et un bouton qui fait `context.go(homePath)`. Elle sert aux routes inconnues, aux
paramètres de recherche manquants et aux types de contenu inconnus.

## Points ouverts

Ces écarts existent dans le code au moment où ce document est écrit :

- `main` lève une exception hors Android, alors que [../../CLAUDE.md](../../CLAUDE.md) cible aussi iOS.
- `ErrorRoutePage` est un `StatelessWidget` et ses textes sont en dur (`'Page not found'`, et le libellé du bouton est
  la chaîne littérale `'context.loc.errorRouteBackButton'`).
- Le `title` du `MaterialApp` vaut `'Data SL Consulting Tools'`.
