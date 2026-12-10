# Le journal des échanges

Le scope `exchange` des ressources garde ce qui reste d'une rencontre avec un pair, une fois la connexion fermée. Le
déroulé de l'échange lui-même est raconté dans [../exchange/](../exchange/).

Code : [`lib/infra/resources/exchange/`](../../lib/infra/resources/exchange/). Lecture et écriture :
[../repositories/](../repositories/).

## `ExchangeLog`

Fichier : [`exchange_log.entity.dart`](../../lib/infra/resources/exchange/exchange_log/exchange_log.entity.dart).

L'échange se fait téléphone en poche, sans écran. Quand quelque chose ne marche pas, il faut pouvoir comprendre après
coup : qui a été croisé, ce qui a été échangé, où ça s'est arrêté. Chaque rencontre laisse une ligne, qu'elle ait
abouti, échoué ou jamais commencé. Le journal reste sur le téléphone et ne voyage jamais.

| Champ               | Type                 | Sens                                                                 |
| ------------------- | -------------------- | -------------------------------------------------------------------- |
| `createdAt`         | `DateTime`           | Début de la rencontre                                                |
| `peerAddress`       | `String`             | Adresse Bluetooth du pair à cet instant                              |
| `outcome`           | `ExchangeLogOutcome` | Issue de la rencontre                                                |
| `isInitiator`       | `bool?`              | Ce téléphone a appelé le pair ; `null` si aucune connexion n'a abouti |
| `duration`          | `Duration`           | Durée de l'échange                                                   |
| `awaitedStep`       | `ExchangeLogStep?`   | Étape attendue quand l'échange a pris fin ; `null` sans échange      |
| `sentBytes`         | `int`                | Octets envoyés                                                       |
| `receivedBytes`     | `int`                | Octets reçus                                                         |
| `importedContents`  | `int`                | Contenus enregistrés                                                 |
| `rejectedContents`  | `int`                | Contenus écartés                                                     |
| `importedReactions` | `int`                | Réactions enregistrées                                               |
| `rejectedReactions` | `int`                | Réactions écartées                                                   |
| `removedContents`   | `int`                | Contenus supprimés ensuite pour respecter la limite de stockage      |

`peerAddress` est renouvelée régulièrement par le téléphone du pair : elle regroupe des rencontres proches dans le
temps, sans identifier une personne.

### `ExchangeLogOutcome`

[`exchange_log_outcome.enum.dart`](../../lib/infra/resources/exchange/exchange_log/exchange_log_outcome.enum.dart).

| Valeur                | Entier | Sens                                                        |
| --------------------- | ------ | ----------------------------------------------------------- |
| `success`             | 0      | Réussi                                                      |
| `incompatibleVersion` | 1      | Le pair parle une autre version du protocole                |
| `protocolViolation`   | 2      | Le pair a envoyé des octets incohérents                     |
| `localError`          | 3      | Ce téléphone n'a pas pu lire sa base ou écrire ce qu'il a reçu |
| `peerError`           | 4      | Le pair a abandonné                                         |
| `transportClosed`     | 5      | Connexion perdue                                            |
| `timeout`             | 6      | Le pair ne répond plus, ou durée maximale dépassée          |
| `cancelled`           | 7      | L'utilisateur a interrompu                                  |
| `connectionFailed`    | 8      | Pair vu, mais connexion impossible                          |
| `peerDelayed`         | 9      | Pair vu, mais ignoré : le dernier échange est trop récent   |

### `ExchangeLogStep`

[`exchange_log_step.enum.dart`](../../lib/infra/resources/exchange/exchange_log/exchange_log_step.enum.dart) :
`hello`, `offer`, `request`, `data`, `done`. Ce sont les étapes du protocole (voir
[../exchange/04-session.md](../exchange/04-session.md)), mais le journal a **son propre enum** : il ne dépend pas du
code du protocole, et un changement de protocole ne casse pas les lignes déjà écrites.

## `Keychain` et `PrivateKey`

Fichier : [`keychain.entity.dart`](../../lib/infra/resources/exchange/keychain/keychain.entity.dart).

Un `Keychain` regroupe les clés privées (`PrivateKey`) qui permettraient de déchiffrer les contenus d'un sub, avec
plusieurs clés possibles après une rotation.

| Classe       | Champ       | Type               | Sens                                      |
| ------------ | ----------- | ------------------ | ----------------------------------------- |
| `Keychain`   | `label`     | `String`           | Libellé lisible                           |
| `Keychain`   | `subId`     | `String`           | Sub dont il déchiffre les contenus        |
| `Keychain`   | `keys`      | `List<PrivateKey>` | Clés disponibles                          |
| `PrivateKey` | `value`     | `String`           | Valeur brute                              |
| `PrivateKey` | `createdAt` | `DateTime`         | Date, pour ordonner les clés              |

**État actuel** : rien ne s'en sert. Il n'y a ni table, ni implémentation, et `KeychainRepository` est une interface
vide, à compléter quand un premier use case en aura besoin.
