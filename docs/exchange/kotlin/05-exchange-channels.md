# `ExchangeChannels` : le pont, côté Kotlin

Fichier : `android/app/src/main/kotlin/com/example/bedbug/exchange/ExchangeChannels.kt`.

La liste complète des méthodes et des événements, avec leur pendant Dart, est dans [../07-pont.md](../07-pont.md).
Ce document explique comment le pont est construit, et pourquoi.

## Responsabilité

Tout ce qui traverse la frontière Kotlin ↔ Dart passe ici, et nulle part ailleurs (à part la demande de permissions,
tenue par `MainActivity`). Le pont :

- reçoit les appels de Dart et les traduit en actions sur le service ou la radio ;
- remet à Dart les événements produits sur n'importe quel thread ;
- décide si l'échange peut démarrer (permissions, Bluetooth, matériel).

C'est un `object` : il existe une fois par processus, comme le moteur Flutter sur lequel il est branché.

## Deux canaux, un par sens

| Canal | Type Flutter | Sens | Pourquoi ce type |
| ------------------------- | --------------- | ------------- | -------------------------------------------------------- |
| `bedbug/exchange` | `MethodChannel` | Dart → Kotlin | Un appel, une réponse : idéal pour `start` ou `send` |
| `bedbug/exchange/events` | `EventChannel` | Kotlin → Dart | Un flux continu, sans demande préalable de Dart |

Un `MethodChannel` dans l'autre sens aurait aussi pu servir, mais l'`EventChannel` donne à Dart un `Stream` naturel, et
à Kotlin un moyen simple de savoir si quelqu'un écoute.

## Le branchement

`attach` est appelé une seule fois, par `SharedFlutterEngine`, **avant** que `main()` ne tourne. Les canaux existent
donc avant que Dart ne puisse les utiliser, que l'app ait été ouverte par l'utilisateur ou relancée par Android.

```kotlin
MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
    when (call.method) {
        "start" -> result.success(start(context))
        "stop" -> {
            ExchangeService.stop(context)
            result.success(null)
        }
        "send" -> send(call, result)
        "confirm" -> {
            radio?.confirmSuccess(call.argument<Int>("id")!!)
            result.success(null)
        }
        "close" -> {
            radio?.connection(call.argument<Int>("id")!!)?.close()
            result.success(null)
        }
        else -> result.notImplemented()
    }
}
```

Le `context` conservé est le contexte applicatif : il sert à lancer et arrêter le service, et ne retient aucune
activité.

## Savoir si Dart écoute

```kotlin
@Volatile
private var eventSink: EventChannel.EventSink? = null

val hasListener: Boolean
    get() = eventSink != null
```

`onListen` renseigne `eventSink`, `onCancel` le remet à `null`. Côté Dart, `BlePeerLinkGateway` s'abonne au premier
`start` et ne se désabonne jamais.

`hasListener` sert à `ExchangeRadio.open` : une connexion qui arrive alors que personne n'écoute est fermée aussitôt.
Sans ce garde-fou, le pair attendrait 15 secondes un HELLO qui ne viendrait jamais, et la radio resterait réservée.

## Émettre depuis n'importe quel thread

```kotlin
fun emit(event: Map<String, Any>) {
    mainHandler.post { eventSink?.success(event) }
}
```

Flutter impose d'utiliser les canaux depuis le thread principal, alors que les événements naissent sur les threads de
lecture, de connexion ou d'acceptation. Tout passe donc par `mainHandler`, une file sur le thread principal.

Cette file a une seconde vertu : elle garde l'ordre. `connected` est posté avant que le thread de lecture ne démarre,
donc avant le premier `data` ; `closed` est posté par la fermeture, après le dernier `data`. Dart reçoit toujours
`connected`, puis les `data`, puis `closed`.

Un événement émis quand personne n'écoute est perdu (`eventSink?.`). C'est acceptable : sans écouteur, aucune
connexion n'est ouverte, et `stopped` n'intéresse personne.

## `start` : décider si l'échange peut démarrer

```kotlin
private fun start(context: Context): String {
    if (radio != null) {
        return "started"
    }
    if (!ExchangePermissions.areGranted(context)) {
        return "permissionDenied"
    }
    val adapter = context.getSystemService(BluetoothManager::class.java)?.adapter ?: return "unavailable"
    if (!adapter.isEnabled) {
        return "bluetoothOff"
    }
    if (adapter.bluetoothLeAdvertiser == null) {
        return "unavailable"
    }
    return try {
        ExchangeService.start(context)
        "started"
    } catch (error: IllegalStateException) {
        Log.w(TAG, "Service d'échange refusé par Android", error)
        "unavailable"
    }
}
```

| Vérification | Réponse si elle échoue | Pourquoi dans cet ordre |
| -------------------------------------- | ---------------------- | -------------------------------------------------------- |
| La radio tourne déjà | `started` | Relance par Android : Dart se raccorde, rien à refaire |
| Permissions indispensables | `permissionDenied` | Sans elles, même lire l'adaptateur peut échouer |
| Adaptateur Bluetooth présent | `unavailable` | Téléphone sans Bluetooth |
| Bluetooth activé | `bluetoothOff` | Le seul cas que l'utilisateur peut corriger d'un geste |
| `bluetoothLeAdvertiser` disponible | `unavailable` | Certains téléphones scannent en BLE mais ne savent pas s'annoncer |
| `startForegroundService` accepté | `unavailable` | Android refuse le lancement si l'app n'est pas à l'écran |

Chaque réponse correspond à un message différent côté Dart, parce que chacune appelle une réaction différente de
l'utilisateur : accorder une permission, activer le Bluetooth, ou renoncer.

`started` veut dire « service demandé ». Le passage au premier plan et l'ouverture du serveur L2CAP ont lieu juste
après, dans `ExchangeService.onStartCommand`. S'ils échouent, Dart l'apprend par l'événement `stopped`.

## `send` : la contre-pression

```kotlin
private fun send(call: MethodCall, result: MethodChannel.Result) {
    val connection = radio?.connection(call.argument<Int>("id")!!)
    if (connection == null) {
        result.error("closed", "connexion fermée", null)
        return
    }
    connection.send(call.argument<ByteArray>("bytes")!!) { error: IOException? ->
        mainHandler.post {
            if (error == null) {
                result.success(null)
                return@post
            }
            result.error("closed", error.message, null)
        }
    }
}
```

La réponse n'est **pas** envoyée tout de suite : elle attend que le thread d'écriture de `PeerConnection` ait remis les
octets à la radio. Comme `ExchangeSession` attend chaque réponse avant d'envoyer le morceau suivant, Dart envoie au
rythme de la radio, sans accumuler des mégaoctets dans une file.

La réponse est postée sur le thread principal, parce que `result.success` est un appel Flutter.

Une connexion fermée, ou une écriture qui échoue, répond une erreur de code `closed`. Côté Dart, elle devient une
`PlatformException`, que la session traduit en `transportClosed`.

## Les autres méthodes

| Méthode | Si la radio est arrêtée, ou la connexion fermée |
| --------- | ------------------------------------------------------------------- |
| `stop` | `stopService` sur un service arrêté est sans effet |
| `confirm` | Sans effet (`radio?.`, puis `connection(id)` vaut `null`) |
| `close` | Sans effet : une connexion fermée ne se referme pas |

Ces trois méthodes répondent toujours `null` : Dart n'a rien à décider de leur résultat. Seul `send` peut échouer,
parce qu'un envoi perdu change le sort de la session.

## Ce que le pont ne fait pas

- Il ne vérifie pas le contenu des octets : il ne connaît pas les trames.
- Il ne garde aucune connexion : c'est la radio qui sait laquelle est active.
- Il ne relance rien : un `start` alors que la radio tourne répond `started` sans toucher au service.
