# `ExchangeRadio` : le chef d'orchestre

Fichier : `android/app/src/main/kotlin/com/example/bedbug/exchange/ExchangeRadio.kt`.

## Responsabilité

Relier les trois morceaux de la radio : le serveur L2CAP qui attend les appels, la découverte qui trouve les pairs, et
la connexion de l'échange en cours. C'est la seule classe qui prend des décisions en Kotlin :

- **qui appelle** : le téléphone au plus petit identifiant éphémère ;
- **quand rappeler** : 30 secondes après une tentative, 10 minutes après un succès confirmé par Dart ;
- **combien à la fois** : un seul échange, la découverte coupée pendant ce temps.

Elle est créée et possédée par `ExchangeService`, et vit exactement aussi longtemps que lui.

## Les constantes

| Constante | Valeur | Rôle |
| ------------------------- | ----------- | --------------------------------------------------------------------- |
| `COOLDOWN_MILLIS` | 10 minutes | Délai avant de recontacter un pair après un échange confirmé |
| `RETRY_MILLIS` | 30 secondes | Délai avant de recontacter un pair après une simple tentative |
| `ID_ROTATION_MILLIS` | 15 minutes | Durée de vie de l'identifiant éphémère |
| `WAKE_LOCK_TIMEOUT_MILLIS` | 2 minutes | Durée maximale du verrou de réveil, au-delà des 90 s d'une session |

Les délais sont mesurés avec `SystemClock.elapsedRealtime()`, qui continue d'avancer quand le processeur dort et ne
saute pas si l'utilisateur change l'heure du téléphone.

## L'état

| Champ | Type | Thread(s) qui l'utilisent | Rôle |
| --------------------- | ---------------------------------- | --------------------------------- | ------------------------------------------- |
| `isRunning` | `AtomicBoolean` | Tous | La radio tourne |
| `isBusy` | `AtomicBoolean` | Principal, acceptation, connexion | Un échange occupe la radio |
| `localId` | `ByteArray`, `@Volatile` | Principal | Identifiant éphémère de 4 octets |
| `psm` | `Int` | Principal | Numéro du canal L2CAP de ce téléphone |
| `nextAttemptAt` | `ConcurrentHashMap<String, Long>` | Principal (`onPeerSeen`, `confirm`) | Pair → prochaine tentative autorisée |
| `reportedDelays` | `ConcurrentHashMap<String, Long>` | Principal | Pair → délai déjà signalé à Dart |
| `serverSocket` | `BluetoothServerSocket?` | Principal | Serveur L2CAP |
| `connectingSocket` | `BluetoothSocket?`, `@Volatile` | Connexion, principal | Socket en train de se connecter |
| `activeConnection` | `PeerConnection?`, `@Volatile` | Tous | La connexion de l'échange en cours |
| `nextConnectionId` | `AtomicInteger` | Acceptation, connexion | Compteur des identifiants partagés avec Dart |
| `wakeLock` | `PowerManager.WakeLock` | Tous | Garde le processeur éveillé |

Plusieurs threads touchent cet état, d'où les types atomiques et `@Volatile`. Il n'y a aucun `synchronized` : la seule
section critique, réserver la radio, tient dans un `compareAndSet` (`beginExchange`).

## Les états de la radio

```mermaid
stateDiagram-v2
    [*] --> Arretee
    Arretee --> Decouverte : start() — serveur L2CAP ouvert
    Arretee --> Arretee : start() — serveur impossible, onFailure
    Decouverte --> Reservee : beginExchange() — pair à appeler, ou appel entrant
    Reservee --> Connectee : open() — connected envoyé à Dart
    Reservee --> Decouverte : endExchange() — connexion impossible
    Reservee --> Decouverte : open() sans écouteur Dart — connexion refermée
    Connectee --> Decouverte : PeerConnection fermée — closed, endExchange()
    Decouverte --> Arretee : stop()
    Reservee --> Arretee : stop()
    Connectee --> Arretee : stop()
    Decouverte --> Arretee : serveur L2CAP interrompu — onFailure

    state Decouverte {
        [*] --> AnnonceEtScan
        AnnonceEtScan --> AnnonceEtScan : rotation de l'identifiant (15 min)
    }
```

| État | `isRunning` | `isBusy` | Découverte | Verrou de réveil |
| ------------ | ----------- | -------- | ---------- | ---------------- |
| Arrêtée | `false` | — | Coupée | Libre |
| Découverte | `true` | `false` | Active | Libre |
| Réservée | `true` | `true` | Coupée | Tenu |
| Connectée | `true` | `true` | Coupée | Tenu |

Le serveur L2CAP, lui, écoute tout le temps que la radio tourne, même pendant un échange : c'est ce qui permet de
refuser proprement un second appel.

## Démarrer et arrêter

```kotlin
fun start() {
    val bluetooth = adapter
    if (bluetooth == null || !isRunning.compareAndSet(false, true)) {
        return
    }
    val server = try {
        bluetooth.listenUsingInsecureL2capChannel()
    } catch (error: IOException) {
        Log.w(TAG, "Serveur L2CAP impossible", error)
        isRunning.set(false)
        onFailure()
        return
    }
    serverSocket = server
    psm = server.psm
    Thread { acceptConnections(server) }.start()

    discovery = BleDiscovery(bluetooth, ::onPeerSeen).also { it.start(localId, psm) }
    mainHandler.postDelayed(idRotation, ID_ROTATION_MILLIS)
}
```

1. Le serveur s'ouvre **avant** la découverte : on n'annonce pas un PSM qui n'existe pas encore.
2. `listenUsingInsecureL2capChannel` choisit lui-même un PSM libre. Il change à chaque démarrage, d'où son annonce.
3. « Insecure » veut dire sans appairage : deux inconnus se connectent sans boîte de dialogue ni code. Le chiffrement
   du lien n'apporterait rien, puisque les pairs ne se connaissent pas ; la confiance est gérée en Dart, à l'import.
4. Le thread d'acceptation bloque sur `accept()` en boucle.

`stop()` défait tout, dans l'ordre inverse, et doit être appelé sur le thread principal :

```kotlin
mainHandler.removeCallbacks(idRotation)
discovery?.stop()
runCatching { serverSocket?.close() }      // débloque accept(), le thread se termine
serverSocket = null
runCatching { connectingSocket?.close() }  // interrompt un connect() bloqué
activeConnection?.close()                  // prévient Dart par closed
nextAttemptAt.clear()
reportedDelays.clear()
```

Fermer un socket depuis un autre thread est la seule façon d'interrompre un appel bloquant d'Android : `accept`,
`connect` et `read` lèvent alors une `IOException`, et leur thread se termine. Les `runCatching` évitent qu'un socket
déjà fermé n'interrompe l'arrêt.

La table des délais est vidée : couper puis relancer l'échange permet de retenter tout de suite un pair, ce qui est
pratique pour tester ([06-tests-et-pannes.md](../06-tests-et-pannes.md)). Le nouvel objet `ExchangeRadio` créé au
redémarrage a de toute façon un nouvel identifiant.

## Un pair est vu : faut-il l'appeler ?

`onPeerSeen` est appelé par `BleDiscovery`, sur le thread principal, à chaque annonce BedBug complète. Il arrive
souvent : plusieurs fois par seconde tant qu'un pair est à portée.

```kotlin
private fun onPeerSeen(device: BluetoothDevice, peerId: ByteArray, peerPsm: Int) {
    val now = SystemClock.elapsedRealtime()
    val peerHex = peerId.joinToString("") { "%02x".format(it) }
    if (compareUnsigned(localId, peerId) >= 0) {
        return
    }
    val nextAttempt = nextAttemptAt[peerHex] ?: 0L
    if (now < nextAttempt) {
        reportDelayedPeer(device, peerHex, nextAttempt, now)
        return
    }
    if (!beginExchange()) {
        return
    }
    nextAttemptAt.values.removeAll { it <= now }
    reportedDelays.keys.retainAll(nextAttemptAt.keys)
    nextAttemptAt[peerHex] = now + RETRY_MILLIS
    Thread { connect(device, peerPsm, peerHex) }.start()
}
```

| Étape | Pourquoi |
| --------------------------------------- | -------------------------------------------------------------------------- |
| `compareUnsigned(localId, peerId) >= 0` | Seul le plus petit identifiant appelle, sinon deux connexions se croiseraient |
| `now < nextAttempt` | Délai en cours : on ne rappelle pas, mais on le note peut-être pour Dart |
| `beginExchange()` | Réserve la radio. Échoue si un échange est déjà en cours |
| `removeAll { it <= now }` | Nettoie les délais expirés : la table ne grossit pas indéfiniment |
| `now + RETRY_MILLIS` | Délai court posé **avant** de connaître l'issue |
| `Thread { connect(…) }` | `connect()` est bloquant : jamais sur le thread principal |

### Qui appelle qui

La règle du plus petit identifiant est symétrique : les deux téléphones font la même comparaison et arrivent à la même
conclusion, sans se parler. La comparaison est faite octet par octet, en non signé, parce que `Byte` est signé en
Kotlin : `0xFF` y vaut `-1`, et serait sinon plus petit que `0x01`.

Si les deux identifiants sont égaux (une chance sur 4 milliards), personne n'appelle. La rotation suivante y remédie.

La table `nextAttemptAt` n'existe que chez l'initiateur, et ça suffit : pour une même paire d'identifiants, c'est
toujours le même qui appelle. Le répondant n'a rien à retenir.

### Le délai court, puis le délai long

Le délai de 30 secondes est posé dès la tentative. Il protège d'une boucle : un pair qui refuse ou rate la connexion
n'est pas rappelé plusieurs fois par seconde. Il ne devient 10 minutes que si Dart confirme la réussite :

```kotlin
fun confirmSuccess(id: Int) {
    val peerHex = connection(id)?.peerHex ?: return
    nextAttemptAt[peerHex] = SystemClock.elapsedRealtime() + COOLDOWN_MILLIS
}
```

Dart appelle `confirm` dès que le lot du pair est importé, avant `DONE`, tant que la connexion existe encore. Côté
répondant, `peerHex` vaut `null` : la confirmation est sans effet, ce qui est juste.

### Signaler un pair ignoré

```kotlin
private fun reportDelayedPeer(device: BluetoothDevice, peerHex: String, nextAttempt: Long, now: Long) {
    if (nextAttempt - now <= RETRY_MILLIS || reportedDelays[peerHex] == nextAttempt) {
        return
    }
    reportedDelays[peerHex] = nextAttempt
    ExchangeChannels.emit(mapOf("event" to "peerDelayed", "peer" to device.address))
}
```

Le journal des échanges veut savoir qu'un pair a été vu mais ignoré. Deux filtres évitent de le remplir :

- seul le délai long est signalé. Un reste de délai supérieur à 30 secondes ne peut venir que d'un succès confirmé ;
- un même délai n'est signalé qu'une fois, `reportedDelays` retenant la fin déjà signalée.

## L'initiateur se connecte

```kotlin
private fun connect(device: BluetoothDevice, peerPsm: Int, peerHex: String) {
    val socket = try {
        device.createInsecureL2capChannel(peerPsm)
    } catch (error: IOException) {
        Log.w(TAG, "Canal L2CAP impossible", error)
        reportConnectionFailure(device)
        endExchange()
        return
    }
    connectingSocket = socket
    try {
        socket.connect()
        val gatt = LinkTuner.tune(context, device)
        open(socket, gatt, peerHex)
    } catch (error: IOException) {
        Log.w(TAG, "Connexion L2CAP impossible", error)
        runCatching { socket.close() }
        reportConnectionFailure(device)
        endExchange()
    } finally {
        connectingSocket = null
    }
}
```

| Étape | API Android | Peut échouer parce que |
| ------------------------- | ----------------------------------------------- | ---------------------------------------------- |
| Créer le socket | `BluetoothDevice.createInsecureL2capChannel(psm)` | Bluetooth coupé, appareil invalide |
| Se connecter | `BluetoothSocket.connect()`, bloquant | Pair parti, PSM périmé, L2CAP mal géré |
| Régler le lien | `LinkTuner.tune`, jusqu'à 3 secondes | Ne lève pas : continue sans réglage |
| Confier à Dart | `open` | — |

`connectingSocket` permet à `stop()` de fermer le socket pendant que `connect()` bloque. Dans ce cas, `connect()` lève
une `IOException`, mais `reportConnectionFailure` ne signale rien, car `isRunning` est déjà `false` : un arrêt voulu
n'est pas un échec de connexion.

Le réglage du lien n'est fait que par l'initiateur : il suffit qu'un des deux demande la priorité haute et la PHY 2M
pour que le lien partagé en profite ([10-link-tuner.md](10-link-tuner.md)).

## Le répondant accepte

```kotlin
private fun acceptConnections(server: BluetoothServerSocket) {
    while (isRunning.get()) {
        val client = try {
            server.accept()
        } catch (error: IOException) {
            if (isRunning.get()) {
                Log.w(TAG, "Serveur L2CAP interrompu", error)
                mainHandler.post(onFailure)
            }
            return
        }
        if (!beginExchange()) {
            runCatching { client.close() }
            continue
        }
        open(client, null, null)
    }
}
```

- `accept()` lève une exception dans deux cas : `stop()` a fermé le serveur (`isRunning` est `false`, fin normale),
  ou le Bluetooth a été coupé (`isRunning` encore `true`). Dans le second cas, la radio ne peut plus rien faire :
  `onFailure` arrête le service, et Dart reçoit `stopped`.
- `onFailure` est posté sur le thread principal, parce qu'il appelle `stopSelf()`, puis `onDestroy`, puis `stop()`.
- Un appel entrant pendant un échange est fermé aussitôt. Chez l'initiateur, ça se traduit par une connexion qui se
  ferme juste après s'être ouverte : il voit `connected` puis `closed`, et sa session finit en `transportClosed`. Il
  retentera après les 30 secondes.

## Confier une connexion à Dart

```kotlin
private fun open(socket: BluetoothSocket, gatt: BluetoothGatt?, peerHex: String?) {
    val connection = PeerConnection(nextConnectionId.incrementAndGet(), socket, gatt, peerHex) { closed ->
        activeConnection = null
        ExchangeChannels.emit(mapOf("event" to "closed", "id" to closed.id))
        endExchange()
    }
    if (!isRunning.get() || !ExchangeChannels.hasListener) {
        connection.close()
        return
    }
    activeConnection = connection
    ExchangeChannels.emit(
        mapOf(
            "event" to "connected",
            "id" to connection.id,
            "peer" to socket.remoteDevice.address,
            "isInitiator" to (peerHex != null),
        ),
    )
    connection.startReading()
}
```

- L'identifiant de connexion est un simple compteur : il sert à Dart pour viser la bonne connexion, et garantit qu'une
  vieille connexion fermée ne peut pas être confondue avec la nouvelle.
- Le callback de fermeture est le seul endroit qui libère la radio après un échange : quoi qu'il arrive à la
  connexion, `endExchange` est appelé une fois.
- La connexion est refermée si la radio s'est arrêtée pendant le `connect`, ou si Dart n'écoute pas.
- `peer` est l'adresse Bluetooth du pair, pour le journal. Elle est aléatoire et renouvelée par Android : ce n'est pas
  un identifiant durable.
- `isInitiator` se déduit de `peerHex` : seul l'initiateur le connaît.

## Réserver et libérer la radio

```kotlin
private fun beginExchange(): Boolean {
    if (!isBusy.compareAndSet(false, true)) {
        return false
    }
    wakeLock.acquire(WAKE_LOCK_TIMEOUT_MILLIS)
    mainHandler.post { discovery?.stop() }
    return true
}

private fun endExchange() {
    if (wakeLock.isHeld) {
        wakeLock.release()
    }
    isBusy.set(false)
    mainHandler.post {
        if (isRunning.get()) {
            discovery?.start(localId, psm)
        }
    }
}
```

| Choix | Pourquoi |
| --------------------------------------------- | --------------------------------------------------------------------------- |
| `compareAndSet` | Le thread principal (appel sortant) et le thread d'acceptation (appel entrant) peuvent réserver en même temps : un seul gagne |
| Verrou pris dès la réservation | Écran éteint, le processeur pourrait se rendormir pendant le `connect` |
| `PARTIAL_WAKE_LOCK`, non compté | Garde le processeur, pas l'écran. Non compté : un seul `release` suffit |
| Délai de 2 minutes | Filet de sécurité : le verrou se libère seul si une fermeture était manquée |
| Découverte coupée via `mainHandler` | `BleDiscovery` ne s'utilise que sur le thread principal |
| Découverte relancée si `isRunning` | Ne pas relancer l'annonce d'une radio arrêtée |

Couper l'annonce et le scan pendant l'échange double à peu près le débit : la puce Bluetooth partage son temps radio
entre tout ce qu'elle fait (mesures de la phase 0, voir [03-connexion.md](../03-connexion.md)).

## L'identifiant éphémère

```kotlin
private fun newLocalId(): ByteArray {
    return ByteArray(BleDiscovery.PEER_ID_SIZE).also { SecureRandom().nextBytes(it) }
}
```

4 octets tirés par `SecureRandom`, remplacés toutes les 15 minutes par `idRotation`. Un observateur qui scanne ne peut
donc pas suivre un téléphone dans la durée grâce à BedBug.

```kotlin
override fun run() {
    localId = newLocalId()
    if (!isBusy.get()) {
        discovery?.stop()
        discovery?.start(localId, psm)
    }
    mainHandler.postDelayed(this, ID_ROTATION_MILLIS)
}
```

Pendant un échange, seul l'identifiant change : la découverte est coupée, et `endExchange` la relancera avec le nouvel
identifiant. La rotation passe par `Handler.postDelayed`, qui ne tourne pas pendant que le processeur dort : en longue
veille, elle attend le réveil suivant. Pendant ce temps, la puce Bluetooth continue d'annoncer l'ancien identifiant.
Le remplacement a donc lieu au plus tôt toutes les 15 minutes, pas exactement toutes les 15 minutes : c'est une limite
de confidentialité connue, pas une panne.

## La découverte, la connexion, de bout en bout

```mermaid
sequenceDiagram
    autonumber
    participant DA as BleDiscovery (Alice)
    participant RA as ExchangeRadio (Alice, plus petit id)
    participant CA as Thread de connexion (Alice)
    participant RB as ExchangeRadio (Bob)
    participant AB as Thread d'acceptation (Bob)
    participant Dart as Dart (chacun)

    DA->>RA: onPeerSeen(device, idBob, psmBob)
    RA->>RA: compareUnsigned < 0, pas de délai en cours
    RA->>RA: beginExchange() — isBusy, verrou, coupe la découverte
    RA->>RA: nextAttemptAt[idBob] = maintenant + 30 s
    RA->>CA: Thread { connect }
    CA->>CA: createInsecureL2capChannel(psmBob)
    CA->>AB: socket.connect()
    AB->>RB: accept() rend un socket
    RB->>RB: beginExchange() — isBusy, verrou, coupe la découverte
    RB->>Dart: connected {id, peer, isInitiator: false}
    RB->>RB: startReading()
    CA->>CA: LinkTuner.tune — GATT, priorité haute, PHY 2M (≤ 3 s)
    CA->>Dart: connected {id, peer, isInitiator: true}
    CA->>CA: startReading()
    Note over Dart: ExchangeSession des deux côtés : HELLO, OFFER, REQUEST, DATA, DONE
    Dart->>RA: confirm {id} — nextAttemptAt[idBob] = maintenant + 10 min
    Note over Dart: chaque session ferme son transport à la fin
    Dart->>RA: close {id}
    RA->>Dart: closed {id}
    RA->>RA: endExchange() — verrou libéré, découverte relancée
    Dart->>RB: close {id}
    RB->>Dart: closed {id}
    RB->>RB: endExchange()
```

Le répondant voit `connected` avant l'initiateur, qui règle encore le lien. Ce n'est pas un problème : la session du
répondant envoie son HELLO, qui attend dans le socket de l'initiateur que celui-ci commence à lire.

## Les erreurs, et leurs traces

| Message `adb logcat` (`ExchangeRadio`) | Cause | Suite |
| ----------------------------------------- | --------------------------------------------------- | ---------------------------------------------------------- |
| `Serveur L2CAP impossible` | `listenUsingInsecureL2capChannel` a échoué au démarrage | `onFailure` : service arrêté, `stopped` |
| `Serveur L2CAP interrompu` | `accept()` a échoué, la radio tournant encore | `onFailure` : service arrêté, `stopped` |
| `Canal L2CAP impossible` | `createInsecureL2capChannel` a échoué | `connectionFailed` à Dart, radio libérée |
| `Connexion L2CAP impossible` | `connect()` a échoué | `connectionFailed` à Dart, radio libérée |

Une erreur de lecture ou d'écriture pendant l'échange n'est pas journalisée ici : elle ferme la connexion, et c'est la
session Dart qui la raconte dans le journal des échanges ([09-peer-connection.md](09-peer-connection.md)).
