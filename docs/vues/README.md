# Les vues : la couche application

Ce dossier décrit tout ce que l'utilisateur voit et touche : les écrans, leurs widgets, leurs notifiers, la navigation
et le design system. Il se lit dans l'ordre, mais chaque document tient seul.

Le code vit dans `lib/application/`. C'est la seule couche qui connaît Flutter : elle n'appelle que des use cases (voir
[../usecases/](../usecases/)) et ne lit les `resources` / `gateways` que pour leurs types. Les règles de codage
complètes sont dans [../../CLAUDE.md](../../CLAUDE.md) : ce dossier explique comment elles s'appliquent, et pourquoi.

| Sujet | Question | Document |
| ------------------- | ------------------------------------------------------------------- | -------------------------------------------------- |
| Navigation | Comment l'app démarre-t-elle, et comment passe-t-on d'une page à l'autre ? | [01-navigation.md](01-navigation.md) |
| Accueil | Comment le fil se charge, se pagine et se rafraîchit ? | [02-accueil.md](02-accueil.md) |
| Détail d'un contenu | Que montre la page d'un contenu, et comment réagit-on ? | [03-detail-contenu.md](03-detail-contenu.md) |
| Création | Comment un contenu est saisi puis publié ? | [04-creation.md](04-creation.md) |
| Dessin | Comment marche l'éditeur, et comment un dessin devient une image ? | [05-dessin.md](05-dessin.md) |
| Échange | Que montre l'onglet Échange, et le journal de debug ? | [06-echange.md](06-echange.md) |
| Recherche | Suggestions, résultats et pagination | [07-recherche.md](07-recherche.md) |
| Signature | Création de la signature, page d'une signature, formulaire de profil | [08-signature.md](08-signature.md) |
| Paramètres | Le menu des réglages et chacune de ses pages | [09-parametres.md](09-parametres.md) |
| Pages de choix | Tags, options d'une liste, bedbugs : les pages qui renvoient une valeur | [10-pages-de-choix.md](10-pages-de-choix.md) |
| Notifiers globaux | Quel état est partagé, par qui, et pourquoi ? | [11-notifiers-globaux.md](11-notifiers-globaux.md) |
| Widgets partagés | Quel widget existe déjà avant d'en créer un ? | [12-widgets-partages.md](12-widgets-partages.md) |
| Design system | Couleurs, icônes, validators, traductions | [13-design-system.md](13-design-system.md) |
| Ajouter un écran | Par où commencer, dans quel ordre ? | [14-ajouter-un-ecran.md](14-ajouter-un-ecran.md) |

## La philosophie en une phrase

**Chaque widget ne se reconstruit que quand ce qu'il affiche change.** Tout le reste découle de cette règle.

## Pourquoi c'est important ici

BedBug est plein d'animations permanentes : bedbugs qui tremblent (effet ghost), barres qui sortent de l'écran au
scroll, ciel qui tourne sur la page d'échange, trait qui suit le doigt dans l'éditeur. Un rebuild de trop sur une page
entière, à chaque pixel de scroll ou à chaque mouvement du doigt, se voit tout de suite sur un téléphone d'entrée de
gamme. Les règles qui suivent servent toutes à garder les rebuilds aussi petits que possible.

### 1. Un écran est statique

Un `*.screen.dart` ne fait que poser des widgets. Il n'appelle jamais `ref.watch`. Ce qui dépend d'un état est découpé
dans le plus petit widget qui l'affiche, et c'est ce widget qui observe l'état.

Exemple réel, `HomeScreen` : il assemble la barre de recherche, le fil et la barre de navigation. Seul `HomeFeed`
observe le fil. Quand le fil se recharge, la barre de recherche et la barre de navigation ne bougent pas.

```dart
// lib/application/screens/home/home.screen.dart (extrait)
return Scaffold(
  body: SafeArea(
    bottom: false,
    child: Column(
      children: [
        HomeCollapsibleBar(/* … */ child: ContentSearchInput(/* … */)),
        const Expanded(child: HomeFeed()),
      ],
    ),
  ),
  bottomNavigationBar: HomeCollapsibleBar(/* … */ child: const HomeNavBar()),
);
```

### 2. Un widget observe au plus un notifier

Un widget qui observerait deux notifiers se reconstruirait quand l'un *ou* l'autre change, même si l'autre n'a aucun
rapport. On le coupe donc en deux widgets, ou on fusionne les deux notifiers s'ils décrivent la même chose.

Seul `ref.watch` compte. N'importe quel widget peut `ref.listen` (pour une snackbar, une navigation) ou appeler
`ref.read(provider.notifier).action()` : ni l'un ni l'autre ne provoque de rebuild.

Quand un widget n'a besoin que d'un morceau d'un état, il l'observe avec `select` : `DrawingUndoButton` ne se
reconstruit que quand « il y a quelque chose à annuler » change, pas à chaque trait.

```dart
final canUndo = ref.watch(drawingEditorNotifierProvider(args).select((state) => state.past.isNotEmpty));
```

### 3. Où vit un notifier

| Cas | Emplacement | Nommage | Exemple |
| --------------------------------------------- | ------------------------------------------ | ------------------------------- | --------------------------------- |
| Observé par **un seul** widget | Dossier du widget, dans son écran | Même nom que le widget | `home_feed/home_feed.notifier.dart` |
| Observé par **plusieurs** widgets | `application/notifiers/` | L'action ou l'état qu'il porte | `trust_settings.notifier.dart` |
| Partagé par plusieurs widgets d'**un** écran construit autour d'un état | `screens/<écran>/notifiers/` | Ce qu'il gère | `drawing_editor/notifiers/` |
| Événement publié par un notifier, appliqué par d'autres | `application/notifiers/` | `<Chose>ChangesNotifier` | `ReactionCountChangesNotifier` |

Un notifier local vit et meurt avec son widget : la plupart sont `autoDispose`, et repartent de zéro à chaque ouverture
de la page. Un notifier global reste en mémoire pour toute l'app.

Le cas `*ChangesNotifier` mérite une explication. Quand l'utilisateur réagit à un contenu depuis sa page de détail, le
fil d'accueil resté dessous doit afficher le nouveau nombre de réactions, sans tout relire. Le notifier de la réaction
publie donc le changement dans `ReactionCountChangesNotifier`, que le fil écoute. Son état est un **journal qui ne fait
que s'allonger**, pas le dernier changement seul : un notifier en pause ne reçoit à son retour que la dernière
notification, et perdrait les autres. Chaque auditeur retient combien d'entrées il a déjà appliquées. Le détail est
dans [11-notifiers-globaux.md](11-notifiers-globaux.md).

### 4. État métier et état d'interface ne se mélangent pas

L'état métier vient d'un use case (les contenus du fil). L'état d'interface est éphémère (de combien de pixels les
barres sont sorties de l'écran). Ils ne partagent jamais un notifier.

`HomeCollapsibleBarNotifier` change à chaque pixel de scroll. S'il vivait dans `HomeFeedNotifier`, toute la liste se
reconstruirait à chaque pixel. Séparé, il ne reconstruit que le cadre des deux barres.

Même logique dans l'éditeur de dessin : le dessin (`DrawingEditorNotifier`), le zoom (`DrawingCanvasZoomNotifier`) et
le trait en cours (`DrawingLiveStrokeNotifier`) sont trois notifiers, parce qu'ils changent à trois rythmes différents.

### 5. Le résultat d'une action revient à l'appelant

Beaucoup de notifiers d'action (`DeleteContentButtonNotifier`, `ReactionComposerSheetNotifier`,
`MediaViewerDownloadButtonNotifier`…) ont un état `void` : il ne porte que le chargement, pour griser le bouton. Leur
méthode retourne `null` en cas de succès, ou le message d'erreur traduit. C'est l'appelant qui décide quoi en faire
(snackbar, fermeture de la page), parce que lui seul le sait.

```dart
final failureMessage = await ref.read(deleteContentButtonNotifierProvider.notifier).delete(contentId);
```

## La navigation en un coup d'œil

Il n'y a pas de `ShellRoute` : les « onglets » de la barre de navigation empilent leur page au-dessus de l'accueil avec
`context.push`, pour que le retour système ramène à l'accueil au lieu de quitter l'app. Le détail est dans
[01-navigation.md](01-navigation.md).

```mermaid
flowchart TD
    splash["/splash"] -->|go : pas de signature| setup["/signature-setup"]
    splash -->|go| home["/home"]
    setup -->|go après enregistrement| home

    home -->|onglet Créer| create["/create"]
    home -->|onglet Échange| exchange["/exchange"]
    home -->|onglet Paramètres| settings["/settings"]
    home -->|faux champ de recherche| search["/search"]
    home -->|tap sur un contenu| detail["/content-detail"]

    search -->|flair ou saisie validée| results["/search/results?flair=… ou ?q=…"]
    search -->|signature| signature["/signatures/:id"]
    results --> detail
    signature --> detail
    detail -->|auteur| signature
    detail -->|média| mediaViewer["/media-viewer"]
    detail -->|dessin| drawingViewer["/drawing-viewer"]
    detail -->|changer de bedbug| reactionPicker["/reaction-picker"]

    create -->|tags| tagPicker["/tag-picker"]
    create -->|nouveau dessin| drawingFormat["/drawing-format"]
    create --> drawingEditor["/drawing-editor"]
    drawingFormat -.->|pop : dessin vide| create
    create -->|pas de compte d'hébergeur| imageHosts
    create -->|pushReplacement après publication| detail

    subgraph settingsRoutes["Sous-routes de /settings"]
        sigSection["signature"]
        language["language"]
        publishing["publishing"]
        imageHosts["image-hosts"]
        trust["trust"]
        storage["storage"]
        ownContents["own-contents"]
        stats["exchange-stats"]
        debug["debug"]
        logs["exchange-logs"]
    end
    settings --> settingsRoutes
    debug --> logs
    ownContents --> detail

    sigSection -->|catalogue| avatarPicker["/avatar-picker"]
    setup -->|catalogue| avatarPicker
    sigSection -->|réseau, police| selectOptions["/select-options"]
```

## Où est le code

```text
lib/main.dart                       démarrage : config, barre d'état, échange passif, runApp
lib/application/app_root.widget.dart MaterialApp.router : thème, langue, router
lib/application/router/              routes, chemins, page d'erreur
lib/application/screens/             un dossier par écran, un sous-dossier par widget à état
lib/application/notifiers/           notifiers globaux
lib/application/widgets/             widgets réutilisés, rangés par famille
lib/application/style/               couleurs, textes, thème, icônes
lib/application/validators/          un validator reactive_forms par fichier
lib/application/formatters/          formateurs de saisie
lib/application/l10n/                fichiers ARB et code généré
lib/application/drawing/             rendu des dessins (rasterizer, pot de peinture)
lib/application/exchange/            session d'échange, voir ../exchange/
```

## Vocabulaire

| Mot | Sens |
| ------------------- | ------------------------------------------------------------------------------------------- |
| Écran (screen) | Une page routée, statique, dans `screens/<écran>/<écran>.screen.dart` |
| Watcher | Variable qui reçoit un `ref.watch` d'un `AsyncNotifier` (`homeFeedNotifierWatcher`) |
| Notifier local | Notifier observé par un seul widget, rangé à côté de lui |
| Notifier global | Notifier observé par plusieurs widgets, dans `application/notifiers/` |
| `*ChangesNotifier` | Journal d'événements écouté par d'autres notifiers, jamais observé par un widget |
| Effet ghost | Double couche qui tremble, la couche du dessous teintée : la signature visuelle de l'app |
| Bedbug | Le petit personnage en kaomoji (`( ノ ^o^)ノ`), avatar d'une signature ou d'une réaction |
| Flair, `f/` | Thème libre d'un contenu (`f/france`) |
| Signature, `s/` | Style d'auteur d'un contenu (pseudo, bedbug, couleur) : pas un compte, voir [08-signature.md](08-signature.md) |
| Whitelist, greylist | Domaines affichés directement, ou floutés jusqu'à confirmation |
