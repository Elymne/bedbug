# Le pont Dart ↔ Kotlin : la référence

Code Kotlin : `ExchangeChannels.kt`, `MainActivity.kt`. Code Dart : `lib/infra/gateways/exchange/peer_link/`,
`lib/infra/gateways/exchange/exchange_transport/`.

Ce document liste **tout** ce qui traverse la frontière entre Dart et Kotlin. Si un nom n'est pas ici, il ne passe pas
le pont. Le pourquoi de chaque choix côté Kotlin est dans
[kotlin/05-exchange-channels.md](kotlin/05-exchange-channels.md).

## Les trois canaux

Les noms sont déclarés deux fois, et doivent rester identiques : dans `peer_link.config.dart` côté Dart, dans les
constantes de `ExchangeChannels` et `MainActivity` côté Kotlin.

| Canal | Type | Sens | Tenu par (Kotlin) | Constante Dart |
| ----------------------------- | --------------- | ------------- | --------------------------------- | ----------------------------- |
| `bedbug/exchange` | `MethodChannel` | Dart → Kotlin | `ExchangeChannels`, toujours | `exchangeMethodChannel` |
| `bedbug/exchange/events` | `EventChannel` | Kotlin → Dart | `ExchangeChannels`, toujours | `exchangeEventChannel` |
| `bedbug/exchange/permissions` | `MethodChannel` | Dart → Kotlin | `MainActivity`, écran ouvert seulement | `exchangePermissionsChannel` |

Les deux premiers sont branchés sur le moteur partagé avant `main()`, et existent même sans écran. Le troisième n'existe
que quand une activité est ouverte, parce qu'une demande de permission a besoin d'un écran.

Les valeurs passent par le codec standard de Flutter : `Int` ↔ `int`, `Boolean` ↔ `bool`, `String` ↔ `String`,
`ByteArray` ↔ `Uint8List`, `Map` ↔ `Map<Object?, Object?>`.

## `bedbug/exchange` : Dart appelle Kotlin

| Méthode | Arguments | Réponse | Erreurs | Appelée par (Dart) |
| --------- | ------------------------------- | ----------------------------------------------------------------- | ------------------------------------- | ----------------------------------------- |
| `start` | — | `started`, `bluetoothOff`, `permissionDenied` ou `unavailable` | — | `BlePeerLinkGateway.start` |
| `stop` | — | `null` | — | `BlePeerLinkGateway.stop` |
| `send` | `id: int`, `bytes: Uint8List` | `null`, **une fois les octets acceptés par la radio** | `closed` : connexion fermée ou écriture ratée | `BleExchangeTransportGateway.send` |
| `confirm` | `id: int` | `null` | — | `BleExchangeTransportGateway.confirmSuccess` |
| `close` | `id: int` | `null` | — | `BleExchangeTransportGateway.close` |
| autre | | `notImplemented` | | |

Ce que chaque méthode fait côté Kotlin :

| Méthode | Effet |
| --------- | ------------------------------------------------------------------------------------------------- |
| `start` | Vérifie permissions, Bluetooth et annonceur, puis lance `ExchangeService`. Répond `started` sans rien faire si la radio tourne déjà |
| `stop` | `ExchangeService.stop` : le service s'arrête, ferme la radio et émet `stopped` |
| `send` | Écrit sur le thread d'écriture de la connexion `id`, répond quand `write` a rendu la main |
| `confirm` | Échange réussi : le pair de la connexion `id` ne sera pas rappelé avant 10 minutes (initiateur seulement) |
| `close` | Ferme la connexion `id`, qui émettra `closed`. Sans effet si elle est déjà fermée |

Côté Dart, le statut de `start` devient un `PeerLinkStartStatus`. Toute valeur inconnue, ou `null`, devient
`unavailable` : un Kotlin plus récent ne peut pas faire planter un Dart plus ancien.

## `bedbug/exchange/events` : Kotlin prévient Dart

Chaque événement est une `Map` avec une clé `event`, plus ses propres champs.

| `event` | Champs | Émis par (Kotlin) | Reçu par (Dart) | Effet côté Dart |
| ------------------ | ---------------------------------------------- | ---------------------------------------- | ------------------------------------------------------ | ------------------------------------------------------------- |
| `connected` | `id: int`, `peer: String`, `isInitiator: bool` | `ExchangeRadio.open` | `BlePeerLinkGateway._onEvent` | Crée un `BleExchangeTransportGateway`, le publie sur `connections` |
| `data` | `id: int`, `bytes: Uint8List` | `PeerConnection.startReading` | `BleExchangeTransportGateway.addReceived` | Ajoute les octets au flux `incoming` de la connexion |
| `closed` | `id: int` | Callback de fermeture, dans `ExchangeRadio.open` | `BleExchangeTransportGateway.markClosed` | Termine le flux `incoming` : la session le voit finir |
| `connectionFailed` | `peer: String` | `ExchangeRadio.reportConnectionFailure` | `BlePeerLinkGateway` → `attempts` | Ligne « Connexion impossible » dans le journal |
| `peerDelayed` | `peer: String` | `ExchangeRadio.reportDelayedPeer` | `BlePeerLinkGateway` → `attempts` | Ligne « Pair ignoré » dans le journal |
| `stopped` | — | `ExchangeService.onDestroy` | `BlePeerLinkGateway` → `stopped` | `PassiveExchangeNotifier` passe à `false` et l'enregistre |

`peer` est l'adresse Bluetooth du pair, telle qu'Android la voit : aléatoire et renouvelée régulièrement.

### Les garanties d'ordre

- Pour une connexion : `connected`, puis zéro ou plusieurs `data`, puis exactement un `closed`.
- Un `closed` peut arriver pour un `id` que Dart n'a jamais vu : la connexion a été refermée avant d'être annoncée.
  `BlePeerLinkGateway` l'ignore (`_transports.remove(id)?.markClosed()`).
- `stopped` arrive après le `closed` de la connexion en cours, s'il y en avait une.
- Un événement émis quand personne n'écoute est perdu. Kotlin n'ouvre de toute façon aucune connexion sans écouteur.

## `bedbug/exchange/permissions` : la demande de permissions

| Méthode | Arguments | Réponse | Appelée par (Dart) |
| --------- | --------- | -------------------------------------------------------------------- | ------------------------------------------ |
| `request` | — | `true` si les permissions indispensables sont accordées, sinon `false` | `BlePeerLinkGateway.requestPermissions` |

Une réponse `null` est lue comme `false`. Sans activité ouverte, l'appel échoue avec une `MissingPluginException` :
c'est pour ça que la reprise automatique ne le fait jamais ([kotlin/02-main-activity.md](kotlin/02-main-activity.md)).

## Côté Dart, qui fait quoi

```mermaid
classDiagram
    direction LR
    class PeerLinkGateway {
        <<interface>>
        +connections Stream~ExchangeTransportGateway~
        +attempts Stream~PeerAttempt~
        +stopped Stream~void~
        +requestPermissions() Future~bool~
        +start() Future~PeerLinkStartStatus~
        +stop() Future~void~
    }
    class BlePeerLinkGateway {
        -transports Map
        -isListening bool
        -onEvent(rawEvent)
    }
    class ExchangeTransportGateway {
        <<interface>>
        +peerAddress String
        +isInitiator bool
        +incoming Stream~Uint8List~
        +send(bytes) Future~void~
        +confirmSuccess() Future~void~
        +close() Future~void~
    }
    class BleExchangeTransportGateway {
        -id int
        +addReceived(bytes)
        +markClosed()
    }
    class PeerAttempt {
        +peerAddress String
        +outcome ExchangeLogOutcome
    }
    PeerLinkGateway <|.. BlePeerLinkGateway
    ExchangeTransportGateway <|.. BleExchangeTransportGateway
    BlePeerLinkGateway --> BleExchangeTransportGateway : crée, une par connexion
    BlePeerLinkGateway ..> PeerAttempt : publie
```

| Classe Dart | Fichier | Rôle |
| ------------------------------- | ----------------------------------------------------- | ------------------------------------------------------- |
| `PeerLinkGateway` | `peer_link/peer_link.gateway.dart` | Contrat : trouver des pairs, s'y connecter |
| `PeerLinkStartStatus` | même fichier | `started`, `bluetoothOff`, `permissionDenied`, `unavailable` |
| `PeerAttempt` | même fichier | Pair vu sans échange : adresse et `ExchangeLogOutcome` |
| `BlePeerLinkGateway` | `peer_link/peer_link.gateway.ble.dart` | Implémentation sur les canaux, aiguille les événements |
| `ExchangeTransportGateway` | `exchange_transport/exchange_transport.gateway.dart` | Contrat d'une connexion : un tuyau d'octets |
| `BleExchangeTransportGateway` | `exchange_transport/exchange_transport.gateway.ble.dart` | Représentation Dart d'une connexion tenue par Kotlin |

`BlePeerLinkGateway` est fourni par `peerLinkGatewayProvider`. Un `BleExchangeTransportGateway`, lui, n'a pas de
provider : il naît d'un événement `connected` et est passé à `ExchangeSession`.

### L'abonnement aux événements

```dart
// Avant `start` : Android ferme toute connexion qu'aucun code Dart n'écoute.
if (!_isListening) {
  _isListening = true;
  exchangeEventChannel.receiveBroadcastStream().listen(_onEvent);
}
```

L'abonnement est fait au premier `start`, une seule fois, et dure autant que l'app. Il n'est jamais annulé, même quand
l'échange est coupé : un `stopped` tardif doit toujours être reçu.

### Qui utilise le pont, au-dessus

| Couche | Classe | Ce qu'elle utilise |
| ------------- | --------------------------------- | -------------------------------------------------------------------- |
| Use case | `StartPeerLinkUsecase` | `requestPermissions` (si demandé), puis `start` |
| Use case | `StopPeerLinkUsecase` | `stop` |
| Application | `PassiveExchangeNotifier` | Écoute `connections`, `attempts`, `stopped` |
| Application | `ExchangeSession` | `incoming`, `send`, `confirmSuccess`, `close` d'une connexion |

Les use cases sont décrits dans [../usecases/](../usecases/), le notifier et la session dans
[04-session.md](04-session.md).

## Tester le pont sans téléphone

`test/unit/ble_peer_link_gateway_test.dart` simule les deux canaux avec les outils de test de Flutter, sans Kotlin. Il
vérifie la traduction des statuts de `start`, l'ordre des octets d'une connexion, la séparation de deux connexions,
le ciblage de `send`, `confirm` et `close`, la remontée d'un envoi refusé en exception, et l'arrêt venu d'Android.

Le côté Kotlin du pont, lui, n'est couvert par aucun test automatisé.
