# `ExchangeService` : rester en vie quand l'écran est fermé

Fichier : `android/app/src/main/kotlin/com/example/bedbug/exchange/ExchangeService.kt`.

## Responsabilité

Garder le processus vivant, et posséder la radio. C'est tout : le service ne contient aucune logique d'échange, et ne
parle pas à Dart, sauf pour dire `stopped` quand il meurt.

Sans lui, Android tue une app en arrière-plan au bout de quelques minutes, et le moteur Flutter partagé avec elle. Un
service **de premier plan** échappe à ça, en contrepartie d'une notification permanente : l'utilisateur voit que l'app
travaille, et peut l'arrêter.

## Cycle de vie

```mermaid
stateDiagram-v2
    [*] --> Demande : ExchangeService.start (startForegroundService)
    [*] --> Demande : relance par Android (START_STICKY)
    Demande --> PremierPlan : onStartCommand, startForeground réussi
    Demande --> Arret : startForeground refusé
    PremierPlan --> PremierPlan : onStartCommand répété, radio déjà là
    PremierPlan --> Arret : bouton Arrêter (ACTION_STOP)
    PremierPlan --> Arret : ExchangeService.stop (Dart « stop »)
    PremierPlan --> Arret : radio en échec (serveur L2CAP)
    PremierPlan --> Tue : Android tue le processus
    Tue --> Demande : Android relance dès qu'il peut
    Arret --> [*] : onDestroy, radio fermée, « stopped » envoyé
```

| Méthode | Quand | Ce qu'elle fait |
| ---------------- | -------------------------------------------- | ------------------------------------------------------------- |
| `start` (statique) | Dart appelle `start` | `startForegroundService` |
| `stop` (statique) | Dart appelle `stop` | `stopService` |
| `onStartCommand` | Chaque démarrage, et l'appui sur « Arrêter » | Passe au premier plan, crée la radio une seule fois |
| `onBind` | Jamais utile | Retourne `null` : le service n'est pas lié |
| `onDestroy` | Tout arrêt, quelle qu'en soit la cause | Ferme la radio, la retire du pont, envoie `stopped` |

### `onStartCommand`, ligne à ligne

```kotlin
if (intent?.action == ACTION_STOP) {
    stopSelf()
    return START_NOT_STICKY
}
try {
    startForeground(NOTIFICATION_ID, buildNotification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
} catch (error: IllegalStateException) {
    Log.w(TAG, "Passage au premier plan refusé", error)
    stopSelf()
    return START_NOT_STICKY
}
if (radio == null) {
    SharedFlutterEngine.get(this)
    val newRadio = ExchangeRadio(applicationContext) { stopSelf() }
    radio = newRadio
    ExchangeChannels.radio = newRadio
    newRadio.start()
}
return START_STICKY
```

1. **`intent?.action`** : lors d'une relance par Android, l'intent est `null`. Le `?.` évite un plantage, et une
   relance est traitée comme un démarrage normal.
2. **`ACTION_STOP`** : l'appui sur « Arrêter » arrive ici, par un `PendingIntent` qui cible le service lui-même. On
   répond `START_NOT_STICKY` : un arrêt voulu ne doit pas être annulé par une relance.
3. **`startForeground`** : Android exige cet appel dans les quelques secondes qui suivent `startForegroundService`,
   sinon il tue l'app. Il est fait avant tout le reste.
4. **`IllegalStateException`** : depuis Android 12, Android refuse souvent qu'une app en arrière-plan passe un service
   au premier plan (`ForegroundServiceStartNotAllowedException`, une sous-classe). Ça arrive surtout lors d'une
   relance. Plutôt que de planter, le service s'arrête : l'échange reprendra à la prochaine ouverture de l'app.
5. **`radio == null`** : `onStartCommand` peut être appelé plusieurs fois sur le même service (Dart rappelle `start`).
   La radio n'est créée qu'une fois.
6. **`SharedFlutterEngine.get(this)`** : crée le moteur Flutter s'il n'existe pas, donc lance `main()`. C'est
   indispensable lors d'une relance sans écran : sans moteur, personne n'écouterait les connexions.
7. **`ExchangeChannels.radio = newRadio`** : rend la radio visible du pont, qui s'en sert pour `send`, `confirm`,
   `close`, et pour répondre `started` sans relancer quoi que ce soit.
8. **`{ stopSelf() }`** : la radio appelle ce callback quand elle ne peut plus fonctionner, typiquement quand le
   Bluetooth est coupé. Le service s'arrête alors, et `onDestroy` prévient Dart.
9. **`START_STICKY`** : si Android tue le processus (mémoire), il recréera le service dès que possible.

### `onDestroy`

```kotlin
override fun onDestroy() {
    radio?.stop()
    radio = null
    ExchangeChannels.radio = null
    ExchangeChannels.emit(mapOf("event" to "stopped"))
    super.onDestroy()
}
```

C'est le seul endroit où l'arrêt est traité, quelle qu'en soit la cause : bouton de la notification, appel `stop` de
Dart, échec de la radio. Dart reçoit donc `stopped` dans tous les cas, et `PassiveExchangeNotifier` enregistre que
l'échange est coupé. Même quand c'est Dart qui a demandé l'arrêt, ce double enregistrement est sans effet.

## La notification

```kotlin
return Notification.Builder(this, CHANNEL_ID)
    .setSmallIcon(R.drawable.ic_notification)
    .setContentTitle(getString(R.string.exchange_notification_title))
    .setContentText(getString(R.string.exchange_notification_text))
    .setContentIntent(openIntent)
    .addAction(stopAction)
    .setOngoing(true)
    .build()
```

| Élément | Valeur | Pourquoi |
| -------------------- | ------------------------------------------------ | ------------------------------------------------------- |
| Canal | `exchange`, importance `IMPORTANCE_LOW` | Pas de son ni de vibration : elle est là en permanence |
| Identifiant | `NOTIFICATION_ID = 1` | Une seule notification pour toute l'app |
| Appui | `getLaunchIntentForPackage` : ouvre l'app | Retrouver la page d'échange |
| Bouton « Arrêter » | `PendingIntent.getService` avec `ACTION_STOP` | Couper l'échange sans ouvrir l'app |
| `setOngoing(true)` | | L'utilisateur ne peut pas la balayer par erreur |
| `FLAG_IMMUTABLE` | Sur les deux `PendingIntent` | Obligatoire depuis Android 12 |

Le canal est recréé à chaque construction de la notification. `createNotificationChannel` est sans effet sur un canal
qui existe déjà : c'est plus simple que de vérifier son existence. Une conséquence : si l'utilisateur a modifié le
canal dans les réglages Android, ses choix sont conservés.

Les textes viennent de `strings.xml` ([01-manifeste-et-gradle.md](01-manifeste-et-gradle.md)).

Depuis Android 13, sans `POST_NOTIFICATIONS`, la notification n'apparaît pas dans le volet, mais le service reste au
premier plan. Depuis Android 14, l'utilisateur peut aussi balayer une notification de service de premier plan malgré
`setOngoing(true)` : le service continue de tourner.

## Arrêt par la notification

```mermaid
sequenceDiagram
    actor User as Utilisateur
    participant Notif as Notification
    participant Service as ExchangeService
    participant Radio as ExchangeRadio
    participant Conn as PeerConnection
    participant Channels as ExchangeChannels
    participant Gateway as BlePeerLinkGateway
    participant Session as ExchangeSession
    participant Notifier as PassiveExchangeNotifier

    User->>Notif: « Arrêter »
    Notif->>Service: onStartCommand(ACTION_STOP)
    Service->>Service: stopSelf(), START_NOT_STICKY
    Service->>Service: onDestroy()
    Service->>Radio: stop()
    Radio->>Radio: retire la rotation, coupe annonce et scan
    Radio->>Radio: ferme le serveur L2CAP et le socket en cours de connexion
    Radio->>Conn: close() si un échange est en cours
    Conn->>Channels: emit closed {id}
    Service->>Channels: radio = null, emit stopped
    Channels-->>Gateway: closed {id}
    Gateway->>Session: flux d'octets terminé
    Session->>Session: fin, transportClosed (ou succès si le lot était importé)
    Channels-->>Gateway: stopped
    Gateway->>Notifier: stopped
    Notifier->>Notifier: état false, choix enregistré
    Note over Notifier: ExchangeScene fait tomber la nuit, l'onglet ne « fantôme » plus
```

## Relance par Android

`START_STICKY` demande à Android de recréer le service s'il tue le processus. Android le fait plus tard, quand la
mémoire le permet, sans aucun écran :

1. Android crée le processus, puis le service, et appelle `onStartCommand(null, …)`.
2. `startForeground` : accepté ou refusé selon la version et les règles d'Android du moment.
3. `SharedFlutterEngine.get` crée le moteur, qui lance `main()`.
4. `main()` lit `passiveExchangeNotifierProvider` : le notifier existe sans aucun widget.
5. Le notifier lit les réglages. Si l'échange était actif, il appelle `StartPeerLinkUsecase` sans demander de
   permissions.
6. Dart s'abonne aux événements, puis appelle `start` : `ExchangeChannels.radio` existe déjà, la réponse est
   `started`.

Entre les étapes 3 et 6, la radio tourne déjà, mais Dart n'écoute pas encore. Une connexion qui arriverait dans cet
intervalle serait fermée aussitôt par `ExchangeRadio.open`, qui vérifie `ExchangeChannels.hasListener`.

Si les réglages disent que l'échange était coupé, Dart ne s'abonne pas : le service tourne alors sans écouteur, et
toute connexion est refusée. Ce cas ne devrait pas se produire, puisque l'arrêt du service précède l'enregistrement du
choix ; il est noté dans les limites de [06-tests-et-pannes.md](../06-tests-et-pannes.md).

Ce qui n'est **pas** géré : le redémarrage du téléphone. Il n'y a pas de récepteur `BOOT_COMPLETED`, donc l'échange
reprend seulement à la prochaine ouverture de l'app.

## Batterie et Doze

Le code ne demande aucune exemption d'optimisation de la batterie (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` n'est pas
déclarée). Il s'appuie sur trois mécanismes :

| Mécanisme | Où | Effet |
| ------------------------------------ | ----------------------- | ----------------------------------------------------------------- |
| Service de premier plan | Ici | Le processus n'est pas tué en arrière-plan |
| Scan filtré, en basse consommation | `BleDiscovery` | La puce Bluetooth écoute, le processeur peut dormir |
| `PARTIAL_WAKE_LOCK` de 2 minutes | `ExchangeRadio` | Le processeur reste éveillé pendant un échange, écran éteint |

Le service ne prend lui-même aucun verrou de réveil : en veille, le processeur dort, et c'est voulu. C'est le scan
matériel qui le réveille quand un BedBug passe. Les minuteurs Android (`Handler.postDelayed`) ne tournent pas pendant
ce sommeil, ce qui explique pourquoi la découverte n'en utilise aucun
([08-ble-discovery.md](08-ble-discovery.md)).

La consommation réelle n'a pas été mesurée, et le comportement sous Doze profond, ou avec les gestionnaires de
batterie agressifs de certains constructeurs, n'a pas été observé.

## Erreurs gérées

| Erreur | Où | Réaction |
| ------------------------------------------- | -------------------- | ------------------------------------------------------- |
| `startForeground` refusé | `onStartCommand` | Journal `Passage au premier plan refusé`, arrêt propre |
| `startForegroundService` refusé | `ExchangeChannels` | Réponse `unavailable` à Dart ([05](05-exchange-channels.md)) |
| Serveur L2CAP impossible ou interrompu | `ExchangeRadio` | Callback `onFailure` → `stopSelf()` |
| Intent `null` (relance) | `onStartCommand` | Traité comme un démarrage |
