# `LinkTuner` : une connexion GATT qui ne transporte rien

Fichier : `android/app/src/main/kotlin/com/example/bedbug/exchange/LinkTuner.kt`.

## Le problème

Le débit d'un lien BLE dépend surtout de deux réglages :

| Réglage | Effet |
| ------------------------- | ------------------------------------------------------------------------ |
| Intervalle de connexion | Plus il est court, plus les deux puces échangent souvent des paquets |
| PHY (couche physique) | La PHY 2M envoie deux fois plus de bits par seconde que la PHY 1M par défaut |

L'API L2CAP d'Android (`BluetoothSocket`) ne permet de demander ni l'un ni l'autre. L'API GATT, si :
`requestConnectionPriority` et `setPreferredPhy` sont des méthodes de `BluetoothGatt`.

## L'astuce

Entre deux téléphones, il n'y a qu'**un seul lien radio** BLE, partagé par tout ce qui passe entre eux. Ouvrir une
connexion GATT vers un appareil déjà connecté en L2CAP ne crée pas un second lien : elle se greffe sur le même. Les
réglages qu'elle demande s'appliquent donc au lien, et le L2CAP en profite.

La connexion GATT ne lit ni n'écrit aucune caractéristique, et BedBug ne déclare aucun serveur GATT. Elle ne sert qu'à
tenir une poignée sur le lien. L'idée vient du prototype de la phase 0.

## Le déroulé

```kotlin
fun tune(context: Context, device: BluetoothDevice): BluetoothGatt {
    val isTuned = CountDownLatch(1)
    val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (newState != BluetoothProfile.STATE_CONNECTED) {
                isTuned.countDown()
                return
            }
            gatt.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH)
            gatt.setPreferredPhy(
                BluetoothDevice.PHY_LE_2M_MASK,
                BluetoothDevice.PHY_LE_2M_MASK,
                BluetoothDevice.PHY_OPTION_NO_PREFERRED,
            )
        }

        override fun onPhyUpdate(gatt: BluetoothGatt, txPhy: Int, rxPhy: Int, status: Int) {
            Log.i(TAG, "PHY envoi $txPhy, réception $rxPhy, statut $status")
            isTuned.countDown()
        }
    }
    val gatt = device.connectGatt(context, false, callback, BluetoothDevice.TRANSPORT_LE)
    if (!isTuned.await(SETUP_TIMEOUT_SECONDS, TimeUnit.SECONDS)) {
        Log.i(TAG, "Pas de réponse PHY sous $SETUP_TIMEOUT_SECONDS s, échange lancé quand même")
    }
    return gatt
}
```

```mermaid
sequenceDiagram
    participant Conn as Thread de connexion
    participant Tuner as LinkTuner
    participant Stack as Pile Bluetooth (thread Binder)

    Conn->>Tuner: tune(context, device)
    Tuner->>Stack: connectGatt(autoConnect = false, TRANSPORT_LE)
    Tuner->>Tuner: await(3 s)
    Stack-->>Tuner: onConnectionStateChange(STATE_CONNECTED)
    Tuner->>Stack: requestConnectionPriority(HIGH)
    Tuner->>Stack: setPreferredPhy(2M, 2M)
    Stack-->>Tuner: onPhyUpdate(txPhy, rxPhy, status)
    Tuner->>Tuner: countDown()
    Tuner-->>Conn: BluetoothGatt (à garder ouvert)
```

| Choix | Pourquoi |
| ------------------------------------------- | ------------------------------------------------------------------------------- |
| Appelé après `socket.connect()` | Le lien existe déjà : la connexion GATT s'y greffe en une fraction de seconde |
| `autoConnect = false` | Connexion directe et immédiate, pas une attente en arrière-plan |
| `TRANSPORT_LE` | Forcer le BLE : un téléphone est aussi un appareil Bluetooth classique |
| `CONNECTION_PRIORITY_HIGH` | Intervalle de connexion court : plus de paquets par seconde, plus de batterie, mais l'échange dure quelques secondes |
| `PHY_LE_2M_MASK` en envoi et en réception | Le lot part dans les deux sens |
| `PHY_OPTION_NO_PREFERRED` | Option qui ne concerne que la PHY codée (longue portée), sans objet ici |
| `CountDownLatch` + 3 secondes | Les callbacks arrivent sur un autre thread : le thread de connexion attend la réponse, sans bloquer pour toujours |

Le latch est libéré dans deux cas : la PHY a été négociée (`onPhyUpdate`, quel qu'en soit le résultat), ou la
connexion GATT a échoué (`newState` différent de `STATE_CONNECTED`). Dans les deux cas, l'échange continue : un lien
non réglé est lent, mais il marche.

Le journal `PHY envoi 2, réception 2, statut 0` signifie que la PHY 2M est active dans les deux sens (`2` vaut
`PHY_LE_2M`, `0` vaut `GATT_SUCCESS`). Un `1` signifie que le lien est resté en PHY 1M.

## Ce qui n'est pas demandé

- **La MTU** : `requestMtu` n'est pas appelé. La MTU GATT ne concerne que les échanges GATT, que BedBug n'utilise pas ;
  la taille des paquets du canal L2CAP est négociée par la pile Bluetooth à son ouverture.
- **La réponse à `requestConnectionPriority`** : `BluetoothGattCallback` n'a pas de callback public qui la signale,
  donc seule la PHY est attendue.

## Cycle de vie de la connexion GATT

| Moment | Qui | Quoi |
| --------------------------- | ----------------------- | ------------------------------------------------- |
| Après `socket.connect()` | `ExchangeRadio.connect` | `LinkTuner.tune` l'ouvre |
| Pendant tout l'échange | `PeerConnection` | La garde ouverte : la fermer pourrait faire perdre les réglages |
| À la fermeture | `PeerConnection.close` | `disconnect()` puis `close()` |

`tune` rend la connexion GATT même si le réglage a échoué : elle doit être fermée dans tous les cas.

Seul l'initiateur règle le lien. Le répondant n'a pas besoin de faire la même demande : les réglages valent pour le
lien entier, dans les deux sens.

## Ce que ça rapporte

| Réglage | Effet mesuré ou attendu |
| ----------------------------- | ------------------------------------------ |
| Couper annonce et scan | Environ 16 → 31 Ko/s, mesuré en phase 0 |
| Priorité de connexion haute | Intervalle de connexion plus court |
| PHY 2M | Mode radio deux fois plus rapide |

Ces mesures viennent d'une seule paire de téléphones, à courte distance. Le gain de `LinkTuner` seul n'a pas été
mesuré à part.

Le coût : jusqu'à 3 secondes de plus avant `connected` chez l'initiateur, si le pair ne répond pas sur la PHY.
