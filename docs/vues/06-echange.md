# L'onglet Échange, et le journal des rencontres

Code : `lib/application/screens/exchange/`, `lib/application/screens/exchange_logs/`,
`lib/application/notifiers/passive_exchange.notifier.dart`.

Routes : `/exchange` (onglet Échange de l'accueil), `/settings/exchange-logs` (page de debug).

Ce document ne décrit que l'interface. La session, le protocole et le Bluetooth sont dans
[../exchange/README.md](../exchange/README.md).

## Ce que voit l'utilisateur

Toute la page est une scène de jour et de nuit :

- **Échange coupé** : la nuit. Un ciel du noir au bleu nuit, la lune levée, et un bedbug endormi qui ronfle
  (`(－＿－)` puis `(－ｏ－)`, avec des `z` qui s'accumulent), dans un halo bleu qui respire.
- **Échange actif** : le jour. Un ciel crème, le soleil levé, et un bedbug qui danse (`└(＾ｏ＾)┐`) en chantant (`♪♫`).
- **Un tap sur le bedbug** le réveille ou l'endort, et lance ou coupe l'échange. Le ciel tourne : la lune se couche
  pendant que le soleil se lève, et le fond change de couleur.
- **Échec** (permission refusée, Bluetooth coupé…) : le bedbug se fâche (`(╬ Ò益Ó)`), le ciel rougit, une snackbar
  explique l'erreur, puis le ciel revient vite à l'état d'avant.

Pourquoi une scène plutôt qu'une case à cocher ? Une case disait la même chose sans rien raconter. Ici, l'état de
l'échange se lit d'un coup d'œil : nuit ou jour.

Le ciel passe sous la barre d'état, rendue transparente. Ses icônes restent lisibles : claires sur un ciel sombre,
foncées sur le ciel du jour. En se fermant, la scène rétablit `appSystemUiOverlayStyle`.

Les statistiques des échanges ne sont pas ici : elles sont dans les paramètres, pour ne pas encombrer la page. Voir
[09-parametres.md](09-parametres.md#statistiques-déchange).

## L'arbre de widgets

```mermaid
flowchart TD
    screen["ExchangeScreen (statique)"]
    screen --> scene["ExchangeScene"]
    scene --> header["AppPageHeader"]
    scene --> ghost["AppGhostEffect"]
    ghost --> frames["AppBedbugFrames"]

    scene -. "listen + read" .-> exchange["PassiveExchangeNotifier (global)"]
    exchange --> start["StartPeerLinkUsecase"]
    exchange --> stop["StopPeerLinkUsecase"]
    exchange --> settings["GetSettingsUsecase / SaveSettingsUsecase"]
    exchange --> session["ExchangeSession (voir ../exchange/)"]
```

## Une animation qui n'observe rien

`ExchangeScene` est un `ConsumerStatefulWidget` qui **n'observe pas** `PassiveExchangeNotifier`. Toute l'animation est
un état d'interface propre au widget, tenu par trois `AnimationController` :

| Contrôleur | Rôle |
| ---------- | ---- |
| `_dayController` | 0 la nuit, 1 le jour ; initialisé depuis l'état de l'échange à l'ouverture |
| `_angerController` | 0 au calme, 1 fâché (ciel rouge) |
| `_breathController` | Respiration lente du halo des astres et du bedbug, en boucle |

Pourquoi ne pas observer le notifier ? L'animation doit démarrer **au tap**, avant que l'échange ait réellement
démarré : la page répond tout de suite. Et en cas d'échec, c'est l'animation qui décide du retour (colère, puis retour
rapide), pas l'état du notifier. Observer le notifier reconstruirait la scène au mauvais moment.

Le notifier est donc :

- **lu** au tap : `ref.read(passiveExchangeNotifierProvider.notifier).setEnabled(isEnabled: …)`, qui retourne `null`
  ou le message d'erreur ;
- **écouté** pour suivre un arrêt venu d'ailleurs (le bouton de la notification Android, ou le Bluetooth coupé) : le
  ciel tourne alors tout seul.

```dart
ref.listen(passiveExchangeNotifierProvider, (previous, next) {
  if (next.isLoading) {
    return;
  }
  if (_isToggling) {
    return;
  }
  _animateTo(isDay: next.value ?? false, duration: _kTransitionDuration);
});
```

`_isToggling` ignore les notifications pendant un changement lancé par un tap : l'animation lui appartient. Un tap
pendant un changement en cours est ignoré.

Vers la nuit, la roue des astres poursuit sa course (`_isNightFalling`) au lieu de rebrousser chemin : le soleil se
couche à droite et la lune se lève à gauche, comme le jour s'est levé. Seul un échec fait rebrousser chemin.

## `PassiveExchangeNotifier`, vu de l'interface

`AsyncNotifier<bool>` global, sans `autoDispose`, lu dès `main` (voir [01-navigation.md](01-navigation.md)). Son état
dit si l'échange est actif.

| Qui | Comment | Pourquoi |
| --- | ------- | -------- |
| `ExchangeScene` | `read` + `listen` | Lancer ou couper, et suivre un arrêt externe |
| `HomeNavBar` | `watch` | Faire « fantômer » l'icône Échange tant qu'il tourne |
| `HomeEmptyFeed` | `watch` | Afficher le conseil et la flèche tant qu'il est coupé |

`setEnabled` enregistre aussi le choix dans les réglages : l'échange reprend tout seul au lancement suivant. Après
chaque session, il recalcule les scores, nettoie le stockage, écrit le journal et ajoute le résultat aux statistiques.
Le déroulé complet est dans [../exchange/README.md](../exchange/README.md).

Effets de bord sur d'autres notifiers, à connaître quand on modifie l'un d'eux :

- `_saveChoice` invalide `publishingSectionNotifierProvider`, sinon sa copie périmée des réglages écraserait ce choix
  à sa prochaine écriture ;
- chaque trace du journal invalide `exchangeLogsListNotifierProvider` ;
- chaque session appelle `exchangeStatsSectionNotifierProvider.notifier.addResult(result)`.

## Le journal des rencontres

`ExchangeLogsScreen` est une page de debug, ouverte depuis Paramètres → Debug. Elle liste une carte par rencontre avec
un pair, de la plus récente à la plus ancienne.

`ExchangeLogsList` observe `ExchangeLogsListNotifier`, qui appelle `GetExchangeLogsUsecase`. Il n'est pas
`autoDispose`, et `PassiveExchangeNotifier` l'invalide à chaque nouvelle trace : la liste se recharge d'elle-même
pendant qu'on la regarde.

Chaque carte montre :

| Ligne | Quand |
| ----- | ----- |
| L'issue (succès, version incompatible, délai dépassé…) | Toujours ; en gris pour `peerDelayed`, en rouge pour un échec |
| Date et heure, adresse du pair | Toujours |
| Initiateur ou répondeur | Si connu |
| Durée, trame attendue (en cas d'échec), octets envoyés et reçus, contenus et réactions importés ou refusés | Si une session a commencé |
| Contenus supprimés par le nettoyage | S'il y en a eu |

La signification de chaque issue et de chaque trame est dans
[../exchange/06-tests-et-pannes.md](../exchange/06-tests-et-pannes.md).
