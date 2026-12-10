# `BleDiscovery` : s'annoncer, et écouter les autres

Fichier : `android/app/src/main/kotlin/com/example/bedbug/exchange/BleDiscovery.kt`.

Le récit est dans [02-decouverte.md](../02-decouverte.md). Ici, le détail des API Android.

## Responsabilité

Deux choses, en continu :

- **annoncer** : diffuser « je suis un BedBug, voici mon identifiant éphémère et mon PSM » ;
- **scanner** : écouter les annonces BedBug, et remonter chacune à `ExchangeRadio` par `onPeerSeen`.

La classe ne décide de rien : elle ne sait pas qui appeler ni quand. Elle ne connaît ni les délais ni les connexions.

Toutes ses méthodes s'utilisent sur le **thread principal** : c'est là qu'`ExchangeRadio` l'appelle, toujours à
travers `mainHandler`. Les callbacks du scan y arrivent aussi, si bien que `onPeerSeen` tourne sur le thread principal.

## Les constantes

| Constante | Valeur | Rôle |
| --------------- | ------------------------------------------ | --------------------------------------------------- |
| `SERVICE_UUID` | `b3db0600-5e1f-4c2a-9d3e-6b6564627567` | Signe tous les BedBug, sert de filtre au scan |
| `PEER_ID_SIZE` | 4 octets | Taille de l'identifiant éphémère, utilisée par la radio |
| `PSM_SIZE` | 2 octets | Taille du PSM annoncé |

Changer l'UUID rendrait les téléphones de deux versions invisibles l'un pour l'autre : c'est une rupture de
compatibilité, comme changer la version du protocole.

## Les états

```mermaid
stateDiagram-v2
    [*] --> Coupee
    Coupee --> Active : start(localId, psm)
    Active --> Active : start() — sans effet
    Active --> Coupee : stop()
    Coupee --> Coupee : stop() — sans effet
```

`isRunning` rend `start` idempotent : la radio peut l'appeler sans savoir si la découverte tourne. `stop`, lui, est
toujours sûr : il n'arrête que ce qui a un callback enregistré.

## L'annonce

Une annonce BLE classique (« legacy ») tient en 31 octets. Un UUID de 128 bits en prend 18 à lui seul, en-tête
compris. L'information est donc répartie entre l'annonce et la **réponse au scan**, 31 octets de plus qu'Android
récupère automatiquement auprès d'un appareil annonceur qui accepte les connexions.

```kotlin
val settings = AdvertiseSettings.Builder()
    .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED)
    .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
    .setConnectable(true)
    .build()
val data = AdvertiseData.Builder()
    .setIncludeDeviceName(false)
    .addServiceUuid(ParcelUuid(SERVICE_UUID))
    .build()
val serviceData = localId + byteArrayOf((psm shr 8).toByte(), psm.toByte())
val scanResponse = AdvertiseData.Builder()
    .setIncludeDeviceName(false)
    .addServiceData(ParcelUuid(SERVICE_UUID), serviceData)
    .build()
```

```text
Annonce              [ UUID de service BedBug ]
Réponse au scan      [ données de service : id (4 octets) | PSM (2 octets, gros-boutiste) ]
```

| Réglage | Valeur | Pourquoi |
| --------------------------- | ------------------------- | ---------------------------------------------------------------- |
| `ADVERTISE_MODE_BALANCED` | Intervalle moyen | Compromis entre batterie et rapidité à être vu |
| `ADVERTISE_TX_POWER_MEDIUM` | Puissance moyenne | Portée de quelques mètres, sans arroser tout un immeuble |
| `setConnectable(true)` | | Sans lui, pas de réponse au scan, et pas de connexion possible |
| `setIncludeDeviceName(false)` | Dans les deux paquets | Le nom du téléphone ne tient pas, et il identifierait son propriétaire |
| `addServiceUuid` | Dans l'annonce | C'est sur lui que filtre le scan des autres |
| `addServiceData` | Dans la réponse au scan | Données rattachées à l'UUID : identifiant et PSM |

L'échec du démarrage arrive par `AdvertiseCallback.onStartFailure(errorCode)` : il est seulement journalisé
(`Annonce impossible, code …`). Les codes les plus courants sont « trop d'annonceurs » (d'autres apps annoncent déjà)
et « données trop grandes ». La découverte continue alors en scan seul : ce téléphone peut encore appeler les pairs
plus petits que lui, mais personne ne peut le trouver.

Si `bluetoothLeAdvertiser` vaut `null` (Bluetooth coupé à l'instant, ou matériel sans annonce), le journal dit
`Annonce BLE indisponible` et rien d'autre ne se passe. Le cas du matériel est normalement écarté avant :
`ExchangeChannels.start` répond `unavailable` sans annonceur.

## Le scan

```kotlin
val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(SERVICE_UUID)).build()
Log.i(TAG, "Filtrage par la puce Bluetooth : ${adapter.isOffloadedFilteringSupported}")
val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_POWER).build()
scanner.startScan(listOf(filter), settings, callback)
```

| Choix | Pourquoi |
| ----------------------------------- | -------------------------------------------------------------------------- |
| `ScanFilter` sur l'UUID | Sans filtre, Android coupe le scan quand l'écran s'éteint |
| Filtrage par la puce | Si `isOffloadedFilteringSupported`, la puce ne réveille le processeur que pour un BedBug |
| `SCAN_MODE_LOW_POWER` | Le scan ne s'arrête jamais : il doit coûter le moins possible |
| Aucun minuteur | `Handler.postDelayed` s'arrête quand le processeur dort : un scan programmé ne démarrerait jamais écran éteint |
| Pas de `setReportDelay` | Chaque annonce est remontée tout de suite, sans lot |

Le mode basse consommation écoute par courtes fenêtres. Un pair est quand même vu en quelques secondes, parce que son
annonce, elle, est répétée en continu.

Le journal de démarrage `Filtrage par la puce Bluetooth : true|false` dit si le téléphone sait filtrer en matériel.
Sur un téléphone qui répond `false`, le processeur est réveillé plus souvent, et la batterie en souffre davantage.

`onScanFailed(errorCode)` est seulement journalisé (`Scan impossible, code …`) : la découverte ne réessaie pas
d'elle-même. Le scan ne reprendra qu'au prochain `start`, après un échange entrant ou à la rotation de l'identifiant.

Attention à un piège d'Android : une app qui démarre trop de scans en peu de temps (de l'ordre de cinq en 30 secondes)
voit les suivants ignorés, parfois **sans** appel à `onScanFailed`. Rien n'apparaît alors dans les journaux de
`BleDiscovery`, seulement dans ceux du système. C'est la raison de fond du délai de 30 secondes entre deux tentatives
vers un même pair : chaque tentative coupe puis relance le scan.

## Lire une annonce

```kotlin
private fun readAdvertisement(result: ScanResult) {
    val serviceData = result.scanRecord?.getServiceData(ParcelUuid(SERVICE_UUID)) ?: return
    if (serviceData.size < PEER_ID_SIZE + PSM_SIZE) {
        return
    }
    val peerId = serviceData.copyOfRange(0, PEER_ID_SIZE)
    val highByte = serviceData[PEER_ID_SIZE].toInt() and 0xFF
    val lowByte = serviceData[PEER_ID_SIZE + 1].toInt() and 0xFF
    onPeerSeen(result.device, peerId, (highByte shl 8) or lowByte)
}
```

- Un résultat sans données de service est ignoré : la réponse au scan arrive parfois après l'annonce, et le résultat
  suivant la portera.
- Des données trop courtes sont ignorées : elles viennent d'une autre version, ou d'un appareil qui imite l'UUID.
- `and 0xFF` lit les octets en non signé : un PSM au-delà de 127 dans un octet donnerait sinon un nombre négatif.
- Des données plus longues sont acceptées : seuls les 6 premiers octets comptent. Une version future pourra y ajouter
  des informations sans rendre les anciennes aveugles.

Rien n'est vérifié de plus : l'identifiant et le PSM peuvent être faux. Au pire, la connexion échoue, et le délai de
30 secondes évite d'insister.

## L'arrêt

```kotlin
fun stop() {
    isRunning = false
    scanCallback?.let { adapter.bluetoothLeScanner?.stopScan(it) }
    scanCallback = null
    advertiseCallback?.let { adapter.bluetoothLeAdvertiser?.stopAdvertising(it) }
    advertiseCallback = null
}
```

Android identifie un scan ou une annonce par son callback : c'est pour ça qu'ils sont gardés. Si le Bluetooth vient
d'être coupé, `bluetoothLeScanner` et `bluetoothLeAdvertiser` valent `null`, et il n'y a plus rien à arrêter : le `?.`
évite le plantage.

`stop` est appelé à chaque début d'échange, puis `start` à chaque fin. Un scan est donc redémarré après chaque échange :
c'est raisonnable tant que les échanges durent quelques secondes, mais un pair qui échouerait en boucle provoquerait
des redémarrages rapprochés, d'où l'importance du délai de 30 secondes.
