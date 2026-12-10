# Session : dans quel ordre parlent les téléphones

Code : `lib/application/exchange/exchange_session.dart` (et son `exchange_session.config.dart`),
`lib/application/notifiers/passive_exchange.notifier.dart`, `lib/logic/usecases/exchange/`,
`lib/infra/gateways/exchange/`.

La session vit dans `application` parce qu'elle appelle les use cases d'échange : seule cette couche en a le droit
(voir [../architecture/](../architecture/)).

## Le format d'une trame

```text
| type (1 octet) | longueur (4 octets, gros-boutiste) | charge utile (N octets) |
```

| Trame | Valeur | Taille maximale | Contenu |
| --------- | ------ | --------------- | ----------------------------- |
| `hello` | `0x01` | 64 octets | Version du protocole |
| `offer` | `0x02` | 64 Ko | Ce que je propose |
| `request` | `0x03` | 64 Ko | Ce que je veux |
| `data` | `0x04` | 1 Mo | Le lot demandé |
| `done` | `0x05` | 0 | Lot reçu et traité |
| `error` | `0x06` | 0 | J'abandonne l'échange |

La taille est vérifiée dès l'en-tête, avant de réserver la mémoire : un pair ne peut pas annoncer 4 Go pour saturer le
téléphone. Les plafonds sont `maxExchangeNegotiationBytes` (64 Ko) et `maxExchangeDataBytes` (1 Mo), dans
`exchange_frame_codec.config.dart`.

Trois gateways se partagent le travail, chacun dans son dossier de `lib/infra/gateways/exchange/` :

| Gateway | Implémentation | Rôle |
| -------------------------------- | ------------------------------------- | ------------------------------------------------------------ |
| `ExchangeFrameCodecGateway` | `BinaryExchangeFrameCodecGateway` | Met une `ExchangeFrame` en octets, fabrique un décodeur neuf |
| `ExchangeFrameDecoderGateway` | `BinaryExchangeFrameDecoderGateway` | Reconstitue les trames à partir des morceaux reçus |
| `ExchangeCodecGateway` | `JsonZlibExchangeCodecGateway` | Met l'offre, la demande et le lot en octets ([05-contenus.md](05-contenus.md)) |

`ExchangeFrame` et l'énumération `ExchangeFrameType` (valeur et taille maximale de chaque type) sont déclarées dans
`exchange_frame_codec.gateway.dart`. La taille de l'en-tête, `exchangeFrameHeaderBytes = 5`, est dans
`exchange_frame_decoder.config.dart`.

### Le décodeur

Le transport découpe le flux comme il veut : une trame peut arriver en dizaines de morceaux, et plusieurs trames dans
le même morceau. Le décodeur garde donc un état entre deux appels :

```mermaid
stateDiagram-v2
    [*] --> EnTete
    EnTete --> EnTete : octets reçus, en-tête incomplet
    EnTete --> Erreur : type inconnu, ou longueur > maximum du type
    EnTete --> EnTete : longueur 0 — trame complète tout de suite
    EnTete --> ChargeUtile : en-tête complet — mémoire réservée
    ChargeUtile --> ChargeUtile : octets reçus, charge incomplète
    ChargeUtile --> EnTete : charge complète — trame rendue
    Erreur --> [*] : DataException, décodeur inutilisable
```

Un décodeur ne sert qu'à une connexion : `ExchangeSession` en crée un par session, avec `createDecoder()`. Sur une
`DataException`, le flux n'a plus de sens, et la session s'arrête en `protocolViolation`.

## Deux versions, à ne pas confondre

| Version | Valeur | Où | Si elle diffère |
| -------------------------- | ------ | -------------------------------------------- | ------------------------------------------------------------- |
| `exchangeProtocolVersion` | 1 | Charge utile de `hello`, un octet | `incompatibleVersion`, dès le HELLO, sans prévenir le pair |
| `exchangeFormatVersion` | 2 | Champ `version` de chaque message JSON | Le codec lève une `DataException` : `protocolViolation` |

La première change quand le déroulé ou les trames changent. La seconde change quand le contenu des messages change
(un champ ajouté au lot, par exemple). Garder les deux séparées permet de faire évoluer le format des contenus sans
toucher à la machine à états.

## Le déroulé

Les deux téléphones jouent le même rôle : il n'y a ni client ni serveur.

```text
HELLO → OFFER → REQUEST → DATA → DONE
```

```mermaid
sequenceDiagram
    participant A as ExchangeSession (Alice)
    participant B as ExchangeSession (Bob)

    A->>B: HELLO (version 1)
    B->>A: HELLO (version 1)
    Note over A: version OK → BuildExchangeOfferUsecase
    Note over B: version OK → BuildExchangeOfferUsecase
    A->>B: OFFER
    B->>A: OFFER
    Note over A: SelectFromExchangeOfferUsecase
    Note over B: SelectFromExchangeOfferUsecase
    A->>B: REQUEST
    B->>A: REQUEST
    Note over A: BuildExchangeBundleUsecase
    Note over B: BuildExchangeBundleUsecase
    A->>B: DATA (par morceaux de 4 Ko)
    B->>A: DATA (par morceaux de 4 Ko)
    Note over A: ImportExchangeBundleUsecase, puis confirm
    Note over B: ImportExchangeBundleUsecase, puis confirm
    A->>B: DONE
    B->>A: DONE
```

Chaque trame reçue est traitée jusqu'au bout, réponse comprise, avant la suivante. Chaque sens suit donc strictement cet
ordre, et la session n'attend qu'un seul type de trame à la fois (`_expectedFrame`) : tout le reste est une violation
du protocole. Seule `error` est acceptée à tout moment.

Ce traitement en série garantit aussi qu'un seul use case écrit dans la base à la fois.

La lecture, elle, ne s'arrête jamais : les trames sont mises en file pendant que la session envoie. C'est ce qui permet
aux deux lots de se croiser. Les envois partent par morceaux de 4 Ko (`exchangeChunkBytes`), et chacun attend la
réponse de Kotlin avant le suivant ([03-connexion.md](03-connexion.md)) : chaque morceau accepté prouve que l'échange
avance.

L'offre n'est construite qu'à la réception du HELLO du pair : inutile de lire la base pour un pair incompatible.

## Quand la session se termine

| Cause | Résultat | Pair prévenu |
| --------------------------- | --------------------- | ------------ |
| `done` reçu | Succès | |
| Autre version du protocole | `incompatibleVersion` | Non |
| Trame incohérente | `protocolViolation` | Oui |
| Erreur locale (base, taille) | `localError` | Oui |
| Le pair envoie `error` | `peerError` | Non |
| Connexion perdue | `transportClosed` | Non |
| Pas de progrès, ou trop long | `timeout` | Non |
| L'utilisateur coupe l'échange | `cancelled` | Oui |

« Trame incohérente » couvre un type inconnu, une trame hors séquence, une taille annoncée trop grande, et un message
que le codec ne sait pas lire. Un use case qui échoue est rangé selon la faute : `invalidOffer`, `invalidRequest` ou
`invalidBundle` sont la faute du pair (`protocolViolation`), tout le reste est local (`localError`).

Prévenir le pair, c'est lui envoyer une trame `error`, pour qu'il s'arrête tout de suite au lieu d'attendre 15
secondes. Elle n'est pas envoyée si un envoi est en cours : elle se mêlerait aux morceaux, et la fermeture suffit à
prévenir. L'envoi de cette trame et la fermeture du transport sont chacun limités à 2 secondes, pour qu'une session
ne reste jamais bloquée sur une connexion déjà morte.

Deux limites de temps : **15 secondes sans progrès** (`defaultExchangeInactivityTimeout`) et **90 secondes au total**
(`defaultExchangeSessionTimeout`). La seconde empêche un pair d'occuper la radio en envoyant juste assez d'octets pour
ne jamais être inactif. Est un progrès : un morceau reçu, ou un morceau envoyé et accepté par la radio.

Une session ne lève jamais d'exception : `run()` rend toujours un `ExchangeSessionResult`, avec la cause de l'échec,
le bilan de l'import, la trame attendue au moment de l'arrêt, et les octets envoyés et reçus.

## Une connexion perdue n'est pas toujours un échec

Une fois le lot du pair importé, tout ce que la rencontre pouvait apporter est acquis : une connexion perdue ou un
silence en attendant `done` ne sont plus des échecs. C'est même la fin normale quand le pair ferme juste après son
propre accusé.

Le lot voyage d'un bloc : une connexion perdue pendant son transfert ne laisse aucun contenu partiel.

`confirmSuccess` est appelé dès l'import, avant `done`, tant que la connexion est encore ouverte. Côté Kotlin, il fait
passer le délai avant de rappeler ce pair de 30 secondes à 10 minutes ([02-decouverte.md](02-decouverte.md)).

## Qui lance la session

`PassiveExchangeNotifier` (`lib/application/notifiers/`) écoute les trois flux de `PeerLinkGateway` :

| Flux | Réaction |
| ------------- | ------------------------------------------------------------------------ |
| `connections` | Crée une session par `exchangeSessionProvider(transport)` et la déroule |
| `attempts` | Note la rencontre dans le journal (« Connexion impossible », « Pair ignoré ») |
| `stopped` | Passe l'état à `false` et enregistre le choix |

Il garde la session en cours dans `_session`, pour pouvoir l'annuler quand l'utilisateur coupe l'échange : le pair est
alors prévenu par `error` avant l'arrêt du service.

Le provider du notifier n'est pas `autoDispose`, et `main()` le lit avant tout écran : il doit vivre même quand Android
relance l'app sans rien afficher ([01-android.md](01-android.md)).

## Après la session

`PassiveExchangeNotifier`, dans l'ordre :

1. supprime les contenus qui pointent vers un domaine absent des listes de l'utilisateur
   (`DeleteUntrustedContentsUsecase`), pour que le nettoyage ne sacrifie pas un contenu accepté à leur place ;
2. recalcule les trois scores (`RecalculateBroadcastScoresUsecase`, `RecalculateDisplayScoresUsecase`,
   `RecalculateSurvivalScoresUsecase`) ;
3. applique la limite de stockage (`EnforceStorageLimitUsecase`), qui s'appuie sur ces scores ;
4. note la rencontre dans le journal des échanges (`SaveExchangeLogUsecase`) ;
5. met à jour `ExchangeStatsSectionNotifier`, affiché dans Paramètres > Statistiques d'échange.

Tout ça a lieu que la session ait réussi ou non : un échec survenu après l'import a quand même apporté des contenus,
et les scores vieillissent de toute façon. Les compteurs
repartent de zéro au redémarrage de l'app, pas le journal.

Les use cases sont détaillés dans [../usecases/](../usecases/).
