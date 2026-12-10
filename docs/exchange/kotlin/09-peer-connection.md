# `PeerConnection` : un tuyau d'octets, deux threads

Fichier : `android/app/src/main/kotlin/com/example/bedbug/exchange/PeerConnection.kt`.

## Responsabilité

Représenter une connexion L2CAP ouverte avec un pair, le temps d'un échange : lire ce qui arrive et le remettre à
Dart, écrire ce que Dart envoie, et se fermer une seule fois, proprement.

Elle ne sait pas qui l'a ouverte (initiateur ou répondant), sauf à travers deux champs facultatifs : `gatt`, la
connexion de réglage à fermer avec elle, et `peerHex`, l'identifiant du pair pour le délai avant de le rappeler. Les
deux valent `null` côté répondant.

## Construction

```kotlin
class PeerConnection(
    val id: Int,
    private val socket: BluetoothSocket,
    private val gatt: BluetoothGatt?,
    val peerHex: String?,
    private val onClosed: (PeerConnection) -> Unit,
)
```

| Paramètre | Fourni par | Rôle |
| ---------- | ------------------------------------- | -------------------------------------------------- |
| `id` | Compteur d'`ExchangeRadio` | Identifiant partagé avec Dart |
| `socket` | `accept()` ou `connect()` | Le canal L2CAP, déjà connecté |
| `gatt` | `LinkTuner.tune`, initiateur seulement | Connexion de réglage du lien |
| `peerHex` | `onPeerSeen`, initiateur seulement | Clé de `nextAttemptAt` pour `confirmSuccess` |
| `onClosed` | `ExchangeRadio.open` | Émet `closed`, libère la radio |

## Pourquoi deux threads

`read` et `write` sur un `BluetoothSocket` sont bloquants. Et les deux téléphones envoient **en même temps** : leurs
lots se croisent.

Avec un seul thread, chaque téléphone écrirait son lot, bloqué tant que le pair ne lit pas, et le pair ferait pareil :
aucun ne lirait jamais, et l'échange se figerait. Chaque sens a donc son thread.

| Thread | Création | Fin |
| --------- | --------------------------------------------- | ---------------------------------------------- |
| Lecture | `startReading()`, un `Thread` dédié | `read` rend `-1`, ou lève une `IOException` |
| Écriture | `Executors.newSingleThreadExecutor()` | `writer.shutdown()` dans `close()` |

## La lecture

```kotlin
fun startReading() {
    Thread {
        val buffer = ByteArray(READ_BUFFER_SIZE)
        try {
            val input = socket.inputStream
            while (true) {
                val count = input.read(buffer)
                if (count < 0) {
                    break
                }
                ExchangeChannels.emit(mapOf("event" to "data", "id" to id, "bytes" to buffer.copyOf(count)))
            }
        } catch (_: IOException) {
            // Connexion coupée : c'est la fin normale de ce thread.
        }
        close()
    }.start()
}
```

- Le tampon fait 4 Ko (`READ_BUFFER_SIZE`). Chaque `read` rend ce qui est arrivé, de 1 octet à 4 Ko : aucune frontière
  de trame n'est respectée. C'est le décodeur Dart qui recolle les morceaux ([04-session.md](../04-session.md)).
- `buffer.copyOf(count)` est indispensable : l'événement part sur le thread principal plus tard, alors que le tampon
  est déjà réutilisé par le `read` suivant.
- La fin du flux (`-1`) et l'exception mènent au même endroit : `close()`. Une connexion coupée n'est pas une erreur
  pour ce thread, c'est sa fin.
- Il n'y a pas de contre-pression en lecture : tout ce qui arrive est envoyé à Dart. C'est sans risque, parce que la
  taille d'une trame est bornée côté Dart (1 Mo au plus) et que le pair envoie au rythme de sa propre radio.

`startReading` est appelé **après** l'émission de `connected` : le premier `data` ne peut pas précéder `connected`
dans la file du thread principal.

## L'écriture

```kotlin
fun send(bytes: ByteArray, onDone: (IOException?) -> Unit) {
    try {
        writer.execute {
            try {
                socket.outputStream.write(bytes)
                onDone(null)
            } catch (error: IOException) {
                onDone(error)
            }
        }
    } catch (_: RejectedExecutionException) {
        onDone(IOException("connexion fermée"))
    }
}
```

- L'executor à un seul thread garantit l'ordre : deux envois partent dans l'ordre où Dart les a faits, sans se mêler.
- L2CAP en mode « connection-oriented » fonctionne par **crédits** : le pair autorise un nombre de paquets, et en
  rend à mesure qu'il lit. `write` bloque tant qu'il n'y a pas de crédits. C'est ce blocage qui ralentit Dart :
  `onDone` n'est appelé qu'une fois les octets acceptés, et `ExchangeChannels` ne répond à Dart qu'à ce moment.
- Un envoi après la fermeture est refusé par l'executor (`RejectedExecutionException`) : il est traduit en
  `IOException`, pour que Dart reçoive la même erreur `closed` que pour une écriture ratée.

Une écriture ratée ne ferme pas la connexion elle-même : c'est la lecture qui le fera, puisque le socket est mort, ou
Dart, qui appelle `close` en terminant sa session.

## Les états d'une connexion

```mermaid
stateDiagram-v2
    [*] --> Creee : PeerConnection(...)
    Creee --> Fermee : close() — radio arrêtée ou Dart n'écoute pas
    Creee --> Ouverte : startReading()
    state Ouverte {
        [*] --> Lecture
        Lecture --> Lecture : read() rend des octets — data
        --
        [*] --> Ecriture
        Ecriture --> Ecriture : send() — write puis onDone
    }
    Ouverte --> Fermee : read() rend -1 ou lève (pair parti, Bluetooth coupé)
    Ouverte --> Fermee : close() par Dart (fin de session)
    Ouverte --> Fermee : close() par ExchangeRadio.stop()
    Fermee --> [*] : onClosed — closed envoyé, radio libérée
```

## La fermeture

```kotlin
fun close() {
    if (!isClosed.compareAndSet(false, true)) {
        return
    }
    runCatching { socket.close() }
    gatt?.disconnect()
    gatt?.close()
    writer.shutdown()
    onClosed(this)
}
```

| Étape | Pourquoi |
| -------------------------------- | ------------------------------------------------------------------------------ |
| `compareAndSet` | `close` peut être appelé par trois threads à la fois (lecture, principal via Dart, arrêt de la radio) : un seul passe |
| `socket.close()` | Débloque `read` et `write`, qui lèvent une `IOException` et rendent la main |
| `gatt.disconnect()` puis `close()` | Libère la connexion de réglage. Sans `close()`, Android garde un client GATT, en nombre limité |
| `writer.shutdown()` | Refuse les envois suivants. L'écriture en cours, débloquée par le socket fermé, se termine |
| `onClosed(this)` | Une seule fois : `closed` à Dart, `activeConnection` remis à `null`, `endExchange()` |

`onClosed` est appelé sur le thread qui a fermé : le thread de lecture le plus souvent, le thread principal quand
c'est Dart ou l'arrêt. `ExchangeRadio` ne fait rien de bloquant dans ce callback, et repasse par `mainHandler` pour
tout ce qui touche à la découverte ou à Flutter.

## Ce que la connexion ne fait pas

- Pas de délai d'inactivité : c'est la session Dart qui abandonne au bout de 15 secondes sans progrès, ou de 90
  secondes au total, puis appelle `close`.
- Pas de reconnexion : une connexion fermée est terminée. Le pair sera retenté par la découverte, après le délai.
- Pas de lecture de MTU ni de taille de paquet : le découpage en paquets L2CAP est fait par la pile Bluetooth.
