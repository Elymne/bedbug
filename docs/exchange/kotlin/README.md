# La partie native, classe par classe

Cette partie ouvre le capot de la couche « Radio » du [récit général](../README.md). Elle s'adresse à qui doit lire,
corriger ou faire évoluer le code Kotlin de `android/app/src/main/kotlin/com/example/bedbug/`.

Si tu veux seulement comprendre ce qui se passe quand deux téléphones se croisent, les documents
[01-android.md](../01-android.md) à [03-connexion.md](../03-connexion.md) suffisent. Ici, on descend au niveau des
threads, des callbacks Android et des cas d'erreur.

| Fichier | Sujet | Document |
| ------------------------------- | ------------------------------------------------------------- | -------------------------------------------------------- |
| `AndroidManifest.xml`, Gradle | Permissions selon les versions, service déclaré, `minSdk` | [01-manifeste-et-gradle.md](01-manifeste-et-gradle.md) |
| `MainActivity.kt` | L'écran, et la demande de permissions | [02-main-activity.md](02-main-activity.md) |
| `ExchangeService.kt` | Le service de premier plan, sa notification, sa relance | [03-exchange-service.md](03-exchange-service.md) |
| `SharedFlutterEngine.kt` | Un seul moteur Flutter pour l'écran et le service | [04-shared-flutter-engine.md](04-shared-flutter-engine.md) |
| `ExchangeChannels.kt` | Le pont avec Dart, côté Kotlin | [05-exchange-channels.md](05-exchange-channels.md) |
| `ExchangePermissions.kt` | Les permissions indispensables, selon la version d'Android | [06-exchange-permissions.md](06-exchange-permissions.md) |
| `ExchangeRadio.kt` | Le chef d'orchestre : serveur, découverte, connexions | [07-exchange-radio.md](07-exchange-radio.md) |
| `BleDiscovery.kt` | Annonce et scan BLE | [08-ble-discovery.md](08-ble-discovery.md) |
| `PeerConnection.kt` | Une connexion L2CAP ouverte, ses deux threads | [09-peer-connection.md](09-peer-connection.md) |
| `LinkTuner.kt` | La connexion GATT qui accélère le lien | [10-link-tuner.md](10-link-tuner.md) |

La référence complète des canaux, côté Kotlin et côté Dart, est dans [../07-pont.md](../07-pont.md).

## Ce que fait le natif, et ce qu'il ne fait pas

Le natif fait trois choses : garder le processus en vie, trouver des téléphones BedBug, et déplacer des octets entre
deux téléphones. Il ne connaît ni les trames, ni les contenus, ni la base de données. C'est voulu :

- le protocole se teste en Dart, en mémoire, sans radio ([06-tests-et-pannes.md](../06-tests-et-pannes.md)) ;
- un futur portage iOS n'aura à refaire que cette couche, pas le protocole ;
- la seule décision prise en Kotlin est « qui appelle qui, et quand » : elle dépend de la radio, pas du contenu.

Le code Kotlin n'utilise **aucune coroutine** : seulement des `Thread`, un `Executor` et des `Handler`. Les API
Bluetooth bloquantes (`accept`, `connect`, `read`, `write`) se marient simplement avec un thread dédié, et chaque
thread a une fin claire : la fermeture de son socket.

## Qui possède qui

```mermaid
classDiagram
    direction LR
    class MainActivity {
        -pendingPermissionResult MethodChannel.Result?
        +provideFlutterEngine(context) FlutterEngine
        +shouldDestroyEngineWithHost() Boolean
        +configureFlutterEngine(engine)
        +onRequestPermissionsResult(code, permissions, results)
        -requestExchangePermissions(result)
    }
    class ExchangeService {
        -radio ExchangeRadio?
        +start(context)$
        +stop(context)$
        +onStartCommand(intent, flags, startId) Int
        +onDestroy()
        -buildNotification() Notification
    }
    class SharedFlutterEngine {
        <<object>>
        -ENGINE_ID String
        +get(context) FlutterEngine
    }
    class ExchangeChannels {
        <<object>>
        -eventSink EventSink?
        +radio ExchangeRadio?
        +hasListener Boolean
        +attach(engine, context)
        +emit(event)
        -start(context) String
        -send(call, result)
    }
    class ExchangePermissions {
        <<object>>
        +required() List~String~
        +areGranted(context) Boolean
    }
    class ExchangeRadio {
        -localId ByteArray
        -nextAttemptAt ConcurrentHashMap
        -isRunning AtomicBoolean
        -isBusy AtomicBoolean
        -serverSocket BluetoothServerSocket?
        -activeConnection PeerConnection?
        +start()
        +stop()
        +connection(id) PeerConnection?
        +confirmSuccess(id)
    }
    class BleDiscovery {
        +SERVICE_UUID$
        +PEER_ID_SIZE = 4$
        +start(localId, psm)
        +stop()
    }
    class PeerConnection {
        +id Int
        +peerHex String?
        +startReading()
        +send(bytes, onDone)
        +close()
    }
    class LinkTuner {
        <<object>>
        +tune(context, device) BluetoothGatt
    }

    MainActivity ..> SharedFlutterEngine : se rattache
    MainActivity ..> ExchangePermissions : demande
    SharedFlutterEngine ..> ExchangeChannels : attach avant main()
    ExchangeChannels ..> ExchangeService : start / stop
    ExchangeChannels ..> ExchangePermissions : vérifie
    ExchangeChannels --> ExchangeRadio : référence
    ExchangeService *-- ExchangeRadio : crée et possède
    ExchangeRadio *-- BleDiscovery
    ExchangeRadio *-- PeerConnection : 0 ou 1
    ExchangeRadio ..> LinkTuner : côté initiateur
    PeerConnection ..> ExchangeChannels : emit data
    ExchangeRadio ..> ExchangeChannels : emit connected, closed…
```

Quatre objets Kotlin (`object`) sont des singletons du processus : `SharedFlutterEngine`, `ExchangeChannels`,
`ExchangePermissions`, et `LinkTuner`, qui n'a aucun état. Ils vivent autant que le processus, comme le moteur Flutter.
Le reste (`ExchangeRadio`, `BleDiscovery`, `PeerConnection`) naît et meurt avec le service.

`ExchangeChannels.radio` est la seule référence partagée entre le service et le pont : le service la renseigne en
créant la radio, et la remet à `null` dans `onDestroy`. Le pont s'en sert pour savoir si l'échange tourne déjà.

## Les threads, en un tableau

| Thread | Créé par | Ce qu'il fait | Comment il s'arrête |
| ----------------------------- | -------------------------------- | ---------------------------------------------------------- | ------------------------------------ |
| Principal | Android | Canaux Flutter, annonce et scan, rotation de l'identifiant | Jamais |
| Acceptation | `ExchangeRadio.start` | `server.accept()` en boucle | Fermeture du serveur L2CAP |
| Connexion, un par tentative | `ExchangeRadio.onPeerSeen` | `connect()` bloquant, puis `LinkTuner.tune` | Fin de la tentative |
| Lecture, un par connexion | `PeerConnection.startReading` | `read()` bloquant, octets envoyés à Dart | `read` rend `-1` ou lève une exception |
| Écriture, un par connexion | `PeerConnection` (`Executor`) | `write()` bloquant, dans l'ordre des envois | `writer.shutdown()` à la fermeture |
| Callbacks GATT | Android (thread Binder) | Réponses de `LinkTuner` | Fermeture de la connexion GATT |

Tout ce qui touche Flutter passe par le thread principal : c'est une exigence des canaux. Les autres threads y
remettent leur travail avec `Handler(Looper.getMainLooper()).post { … }`. Comme tous les événements passent par la même
file, Dart les reçoit dans l'ordre où ils ont été émis : `connected`, puis les `data`, puis `closed`.

## Le démarrage, de bout en bout

```mermaid
sequenceDiagram
    autonumber
    actor Alice
    participant Scene as ExchangeScene (Dart)
    participant Notifier as PassiveExchangeNotifier
    participant Gateway as BlePeerLinkGateway
    participant Activity as MainActivity
    participant Channels as ExchangeChannels
    participant Service as ExchangeService
    participant Radio as ExchangeRadio
    participant Discovery as BleDiscovery

    Alice->>Scene: touche le bedbug
    Scene->>Notifier: setEnabled(isEnabled: true)
    Notifier->>Gateway: StartPeerLinkUsecase → requestPermissions()
    Gateway->>Activity: bedbug/exchange/permissions « request »
    Activity->>Activity: requestPermissions(manquantes)
    Activity-->>Gateway: true
    Gateway->>Gateway: écoute bedbug/exchange/events (une seule fois)
    Gateway->>Channels: bedbug/exchange « start »
    Channels->>Channels: permissions, adaptateur, Bluetooth, annonceur
    Channels->>Service: startForegroundService
    Channels-->>Gateway: "started"
    Note over Channels,Service: « started » veut dire « demandé » : le service démarre juste après
    Service->>Service: onStartCommand → startForeground(notification)
    Service->>Radio: ExchangeRadio(context, onFailure = stopSelf)
    Service->>Radio: start()
    Radio->>Radio: listenUsingInsecureL2capChannel → PSM
    Radio->>Radio: thread d'acceptation
    Radio->>Discovery: start(localId, psm)
    Discovery->>Discovery: startAdvertising + startScan
    Notifier->>Notifier: choix enregistré, état true
```

Le point délicat est l'étape 11 : `start` répond `started` dès que le service est **demandé**. Si Android refuse
ensuite le premier plan, ou si le serveur L2CAP échoue, le service s'arrête aussitôt et Dart reçoit `stopped`, ce qui
remet l'état à `false`. Le détail est dans [03-exchange-service.md](03-exchange-service.md).

## Et iOS ?

Rien n'existe. Le dossier `ios/` est celui généré par Flutter (`AppDelegate.swift`, `SceneDelegate.swift`,
`Info.plist`), sans code Bluetooth ni clé `NSBluetoothAlwaysUsageDescription`. Côté Dart, `main()` lève une exception
dès le lancement si la plateforme n'est pas Android :

```dart
if (defaultTargetPlatform != TargetPlatform.android) {
  throw Exception('Cette application est uniquement compatible Android.');
}
```

Un portage iOS devrait refaire `ExchangeService`, `ExchangeRadio` et la découverte avec CoreBluetooth, en gardant les
mêmes canaux (`bedbug/exchange`, `bedbug/exchange/events`, `bedbug/exchange/permissions`) et les mêmes événements :
tout le Dart au-dessus resterait tel quel. Les contraintes d'iOS en arrière-plan (annonce réduite, scan ralenti) en
feraient un chantier à part entière.
