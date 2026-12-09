# Connexion : comment passent les octets

Code : `ExchangeRadio.kt`, `PeerConnection.kt`, `LinkTuner.kt`, côté Dart
`lib/infra/gateways/exchange/exchange_transport/exchange_transport.gateway.dart` et son implémentation
`exchange_transport.gateway.ble.dart`. Le détail est dans [kotlin/09-peer-connection.md](kotlin/09-peer-connection.md)
et [kotlin/10-link-tuner.md](kotlin/10-link-tuner.md).

## Le tuyau

`ExchangeTransportGateway` est le contrat que voit Dart : un flux d'octets entrants, `send`, `confirmSuccess`, `close`.
Une instance correspond à une connexion. Le protocole ne sait pas ce qu'il y a derrière, ce qui permet de le tester en
mémoire sans radio.

L2CAP ne garantit pas de frontières de messages : un envoi peut arriver en plusieurs morceaux, et plusieurs envois en un
seul. C'est pour ça que nos trames portent leur longueur.

Le canal est ouvert « insecure » (`listenUsingInsecureL2capChannel`, `createInsecureL2capChannel`) : sans appairage, ni
boîte de dialogue, ni code. Deux inconnus doivent pouvoir se connecter, et la confiance se joue en Dart, à l'import.

`BleExchangeTransportGateway` n'est que l'ombre Dart d'une connexion tenue par Kotlin : il porte l'identifiant de la
connexion, et transforme les événements `data` et `closed` en flux d'octets. Voir [07-pont.md](07-pont.md).

## Accélérer le lien

| Réglage | Effet mesuré ou attendu |
| ---------------------------- | ------------------------------------------ |
| Couper annonce et scan | Environ 16 → 31 Ko/s, mesuré en phase 0 |
| Priorité de connexion haute | Intervalle de connexion plus court |
| PHY 2M | Mode radio deux fois plus rapide |

L'API L2CAP ne permet pas de demander les deux derniers. `LinkTuner` ouvre donc une connexion GATT vers le même
appareil, qui ne transporte aucune donnée. Elle partage le lien radio du L2CAP : ses réglages lui profitent. L'attente
est limitée à 3 secondes, pour qu'un pair sans PHY 2M ne bloque pas l'échange.

Ces mesures viennent d'une seule paire de téléphones, à courte distance.

Seul l'initiateur ouvre cette connexion GATT : les réglages valent pour le lien entier. La MTU n'est pas demandée : elle
ne concerne que GATT, et le découpage des paquets L2CAP est laissé à la pile Bluetooth.

## Les threads

Android interdit de bloquer le thread principal, et Flutter impose de l'utiliser pour les canaux.

| Thread | Rôle |
| ----------------------- | ---------------------------------- |
| Principal | Découverte, canaux Flutter |
| Acceptation | Attend les connexions entrantes |
| Connexion | Le `connect` bloquant de l'initiateur |
| Lecture, un par connexion | Transmet les octets reçus à Dart, par morceaux de 4 Ko au plus |
| Écriture, un par connexion | Écrit les envois, dans l'ordre |
| Callbacks GATT (Android) | Réponses du réglage du lien |

Il n'y a aucune coroutine : des `Thread`, un `Executor` à un thread pour l'écriture, et des `Handler` pour revenir au
thread principal. Chaque thread s'arrête quand son socket se ferme.

Lecture et écriture sont séparées parce que les deux téléphones envoient en même temps : sur un seul thread, chacun
attendrait d'avoir fini d'envoyer pour lire, et l'échange se figerait.

## La contre-pression

La réponse à `send` ne part vers Dart qu'une fois les octets acceptés par la radio. `ExchangeSession` attend cette
réponse avant le morceau suivant : elle envoie au rythme de la radio, sans remplir la mémoire.

Ce rythme vient des crédits de L2CAP : le pair autorise un certain nombre de paquets, et en rend à mesure qu'il lit.
Tant qu'il n'en a pas rendu, l'écriture bloque, et la réponse à Dart attend.

## La fermeture

Fermer le socket débloque les threads de lecture et d'écriture, qui s'arrêtent d'eux-mêmes. `PeerConnection.close` ne
s'exécute qu'une fois. Elle ferme aussi la connexion GATT, prévient Dart par `closed`, libère la radio et relance la
découverte.

Le processeur est gardé éveillé pendant un échange (2 minutes au maximum), pour qu'il ne s'endorme pas écran éteint.

## Le repli GATT : reporté

Quelques téléphones gèrent mal L2CAP. Un repli ferait passer les octets par GATT, en petits messages, derrière le même
`ExchangeTransportGateway`. Il demande un serveur GATT, le découpage et le réassemblage des messages, et la gestion du
rythme d'envoi. Il est reporté jusqu'à ce qu'on rencontre un modèle réellement concerné.

Aujourd'hui, un téléphone dont le L2CAP échoue n'échange donc pas.
