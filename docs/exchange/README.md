# L'échange de contenus, de A à Z

Ce document raconte ce qui se passe réellement quand deux téléphones BedBug se croisent. Il se lit d'une traite. Chaque
partie renvoie vers un document plus détaillé, à lire seulement si tu veux creuser ce scope.

| Scope | Question | Document |
| ---------------- | -------------------------------------------------------- | ---------------------------------------------- |
| Android | Pourquoi ça tourne quand l'app est fermée ? | [01-android.md](01-android.md) |
| Découverte | Comment deux téléphones se trouvent-ils ? | [02-decouverte.md](02-decouverte.md) |
| Connexion | Comment passent les octets, et à quelle vitesse ? | [03-connexion.md](03-connexion.md) |
| Session | Dans quel ordre parlent les téléphones ? | [04-session.md](04-session.md) |
| Contenus | Qu'est-ce qui est choisi, envoyé, accepté, refusé ? | [05-contenus.md](05-contenus.md) |
| Tests et pannes | Comment vérifier que ça marche, et comprendre un échec ? | [06-tests-et-pannes.md](06-tests-et-pannes.md) |
| Pont | Qu'est-ce qui passe entre Dart et Kotlin, exactement ? | [07-pont.md](07-pont.md) |
| Natif | Comment chaque classe Kotlin fonctionne-t-elle ? | [kotlin/](kotlin/README.md) |

La partie [kotlin/](kotlin/README.md) descend au niveau des threads et des API Android, classe par classe :

| Document | Sujet |
| -------------------------------------------------------------------------- | ------------------------------------------------------- |
| [kotlin/README.md](kotlin/README.md) | Vue d'ensemble, diagramme des classes, threads, démarrage, iOS |
| [kotlin/01-manifeste-et-gradle.md](kotlin/01-manifeste-et-gradle.md) | Permissions selon les versions, service déclaré, `minSdk` |
| [kotlin/02-main-activity.md](kotlin/02-main-activity.md) | L'écran, le moteur emprunté, la demande de permissions |
| [kotlin/03-exchange-service.md](kotlin/03-exchange-service.md) | Service de premier plan, notification, relance, batterie |
| [kotlin/04-shared-flutter-engine.md](kotlin/04-shared-flutter-engine.md) | Un seul moteur Flutter pour l'écran et le service |
| [kotlin/05-exchange-channels.md](kotlin/05-exchange-channels.md) | Le pont côté Kotlin, la contre-pression |
| [kotlin/06-exchange-permissions.md](kotlin/06-exchange-permissions.md) | Les permissions indispensables |
| [kotlin/07-exchange-radio.md](kotlin/07-exchange-radio.md) | Le chef d'orchestre : qui appelle, quand, combien à la fois |
| [kotlin/08-ble-discovery.md](kotlin/08-ble-discovery.md) | Annonce et scan BLE |
| [kotlin/09-peer-connection.md](kotlin/09-peer-connection.md) | Une connexion L2CAP, ses deux threads, sa fermeture |
| [kotlin/10-link-tuner.md](kotlin/10-link-tuner.md) | La connexion GATT qui accélère le lien |

Pour le reste de l'app : [../architecture/](../architecture/), [../entites/](../entites/),
[../repositories/](../repositories/), [../usecases/](../usecases/), [../vues/](../vues/).

## L'idée en une phrase

Il n'y a aucun serveur : quand deux téléphones sont proches, chacun propose la liste de ce qu'il a, chacun choisit ce
qui l'intéresse, ils s'envoient les contenus choisis, puis ils se quittent.

## Le système en quatre couches

```text
  ┌────────────────────────────────────────────────────────────────┐
  │ Contenus    Que proposer ? Que choisir ? Que garder ?            │  Dart, use cases
  ├────────────────────────────────────────────────────────────────┤
  │ Session     Dans quel ordre parler ? Que faire si ça coupe ?     │  Dart, ExchangeSession
  ├────────────────────────────────────────────────────────────────┤
  │ Pont        Comment Dart et Kotlin se parlent-ils ?              │  canaux Flutter
  ├────────────────────────────────────────────────────────────────┤
  │ Radio       Trouver un téléphone, ouvrir un tuyau d'octets       │  Kotlin
  └────────────────────────────────────────────────────────────────┘
```

```mermaid
flowchart TB
    subgraph Dart
        UC["Use cases d'échange<br/>offre, sélection, lot, import"]
        Session["ExchangeSession"]
        Notifier["PassiveExchangeNotifier"]
        Gateways["BlePeerLinkGateway<br/>BleExchangeTransportGateway"]
    end
    subgraph Kotlin
        Channels["ExchangeChannels"]
        Service["ExchangeService"]
        Radio["ExchangeRadio"]
        Discovery["BleDiscovery"]
        Conn["PeerConnection"]
        Tuner["LinkTuner"]
    end
    Notifier --> Session --> UC
    Notifier --> Gateways
    Session --> Gateways
    Gateways <-->|"bedbug/exchange<br/>bedbug/exchange/events"| Channels
    Channels --> Service --> Radio
    Radio --> Discovery
    Radio --> Conn
    Radio --> Tuner
```

Une règle à retenir : **Kotlin ne comprend rien à ce qu'il transporte**. Il trouve des téléphones et déplace des octets.
Tout ce qui ressemble à une décision (quoi envoyer, quoi accepter) est en Dart. La seule décision prise en Kotlin est
« qui appelle qui, et quand ».

## Le film complet : Alice croise Bob

### 1. Alice active l'échange

Alice ouvre l'onglet Échange (`ExchangeScreen`) et touche le bedbug endormi.

1. `ExchangeScene` appelle `PassiveExchangeNotifier.setEnabled`, qui appelle `StartPeerLinkUsecase`.
2. Le use case demande les permissions Bluetooth, puis demande à Android de démarrer.
3. `ExchangeService` démarre : la notification permanente apparaît. C'est elle qui donne à Android le droit de garder
   l'app en vie.
4. Le service crée `ExchangeRadio`, qui ouvre un serveur L2CAP et lance la découverte.
5. Le choix est enregistré dans les réglages : l'échange reprendra tout seul au prochain lancement.

Le jour se lève sur la page, et l'icône Bluetooth du menu se met à « fantômer ». Alice ferme l'app : l'écran
disparaît, mais le service et le code Dart continuent de tourner. Voir [01-android.md](01-android.md) et
[kotlin/03-exchange-service.md](kotlin/03-exchange-service.md).

### 2. Les deux téléphones se trouvent

Le téléphone d'Alice diffuse en continu une petite annonce : « je suis un BedBug, mon identifiant temporaire est
`a1b2c3d4`, mon canal est le 137 ». Il écoute aussi les annonces des autres, en continu et en basse consommation :
c'est la puce Bluetooth qui filtre, et elle ne réveille le téléphone que si elle voit un BedBug.

Bob fait la même chose. L'un entend l'autre en quelques secondes, même écran éteint.

Pour éviter que les deux se connectent en même temps, **c'est toujours celui qui a le plus petit identifiant qui
appelle**. L'autre attend. Disons que c'est Alice. Voir [02-decouverte.md](02-decouverte.md) et
[kotlin/08-ble-discovery.md](kotlin/08-ble-discovery.md).

### 3. Le tuyau s'ouvre

1. Les deux coupent annonce et scan : la puce Bluetooth partage sa radio, et les garder diviserait le débit par deux.
   Ils gardent aussi le processeur éveillé, au plus 2 minutes.
2. Alice ouvre un canal L2CAP vers Bob. C'est un tuyau d'octets, comme un socket.
3. Alice ouvre aussi une connexion GATT, qui ne transporte rien : elle sert uniquement à demander un lien plus rapide.
4. Kotlin prévient Dart par l'événement `connected`.
5. `PassiveExchangeNotifier` crée une `ExchangeSession`.

Voir [03-connexion.md](03-connexion.md) et [kotlin/07-exchange-radio.md](kotlin/07-exchange-radio.md).

### 4. La conversation

Les deux téléphones ont exactement le même rôle, et chacun envoie la même suite de messages, appelés trames :

```text
Alice                                   Bob
  HELLO   « je parle la version 1 »       HELLO
  OFFER   « voici ce que j'ai »           OFFER
  REQUEST « je veux ceux-là »             REQUEST
  DATA    « voici ce que tu as demandé »  DATA
  DONE    « bien reçu »                   DONE
```

Les deux sens se croisent en même temps : Alice n'attend pas d'avoir tout envoyé pour lire ce que Bob lui envoie. Si une
trame arrive dans le mauvais ordre, l'échange s'arrête. Voir [04-session.md](04-session.md).

### 5. Ce qui est échangé

- **OFFER** : Alice liste jusqu'à 50 contenus, 35 parmi les plus prioritaires et 15 au hasard. Ce ne sont que des
  identifiants et des tailles, pas les contenus.
- **REQUEST** : Bob retire ce qu'il possède déjà ou a déjà vu, puis tire au hasard dans le reste, jusqu'à 30 contenus ou
  200 Ko. C'est toujours **celui qui reçoit qui choisit**.
- **DATA** : Alice envoie les contenus demandés, leurs réactions et les signatures de leurs auteurs.
- **Import** : Bob vérifie tout, car tout ce qui vient d'un pair est falsifiable. Il refuse ce qu'il n'a pas demandé et
  ce qui dépasse les limites, puis enregistre le reste dans sa base.

Voir [05-contenus.md](05-contenus.md).

### 6. La fin

1. Chacun confirme la réussite à Kotlin, et Bob accuse réception avec DONE.
2. La connexion se ferme.
3. `PassiveExchangeNotifier` écarte les contenus de domaines non autorisés, recalcule les scores, applique la limite de
   stockage, note la rencontre dans le journal et met à jour les statistiques d'échange.
4. Annonce et scan reprennent.
5. L'initiateur (Alice) attend 10 minutes avant de recontacter Bob. Si l'échange a échoué, seulement 30 secondes.

Les contenus reçus sont déjà en base, mais la home ne le sait pas : Bob les voit en tirant son fil vers le bas.

### 7. Et avec plus de deux téléphones ?

Un contenu se propage de proche en proche, comme une rumeur. Le même contenu peut arriver par plusieurs chemins, mais il
n'existe qu'une fois sur chaque téléphone, car il est reconnu par son identifiant. Tout ce qui a été reçu est mémorisé
30 jours dans `seen_contents`, ce qui empêche aussi un contenu supprimé de revenir.

Un téléphone n'échange qu'avec un pair à la fois : un troisième attend son tour.

### 8. Et si Alice coupe tout ?

Depuis la page, elle rendort le bedbug : la session en cours est annulée (Bob en est prévenu), puis le service
s'arrête. Depuis la notification, le bouton « Arrêter » arrête directement le service : Dart l'apprend par l'événement
`stopped`, et la nuit tombe sur la page. Voir [kotlin/03-exchange-service.md](kotlin/03-exchange-service.md).

## Et iOS ?

Rien n'existe : `ios/` est le squelette généré par Flutter, et `main()` refuse de démarrer hors d'Android. Seule la
couche Radio serait à refaire, derrière les mêmes canaux. Voir [kotlin/README.md](kotlin/README.md).

## Où est le code

```text
android/app/src/main/AndroidManifest.xml          permissions, service déclaré
android/app/src/main/kotlin/com/example/bedbug/   MainActivity
  exchange/                                        la radio, le service, le pont, en Kotlin
lib/application/exchange/                          la session
lib/application/notifiers/                         PassiveExchangeNotifier
lib/application/screens/exchange/                  la page de l'onglet Échange (le bedbug)
lib/application/screens/settings/                  statistiques d'échange
lib/application/screens/exchange_logs/             le journal des échanges
lib/infra/gateways/exchange/                       pont (peer_link, exchange_transport), trames, codec
lib/infra/resources/exchange/                      journal des échanges, Keychain
lib/logic/usecases/exchange/                       démarrage, offre, sélection, lot, import, journal, scores
lib/infra/resources/content/                       contenus, réactions, « déjà vus »
```

## Vocabulaire

| Mot | Sens |
| ----------------------- | -------------------------------------------------------------------------------- |
| Pair | L'autre téléphone |
| Annonce BLE | Petit message diffusé en continu, 31 octets au maximum |
| Réponse au scan | 31 octets de plus, récupérés automatiquement par celui qui scanne |
| Scan | Écouter les annonces autour de soi |
| L2CAP | Canal d'octets entre deux appareils, comparable à un socket TCP |
| PSM | Numéro d'un canal L2CAP, comparable à un port réseau |
| Crédits L2CAP | Paquets que le pair autorise à lui envoyer : c'est ce qui ralentit l'écriture |
| GATT | L'autre façon de parler en BLE, par petites valeurs lues et écrites |
| PHY 2M | Mode radio BLE deux fois plus rapide que le mode par défaut |
| Initiateur, répondant | Celui qui appelle (le plus petit identifiant), celui qui attend l'appel |
| Trame | Un message de notre protocole : type, longueur, charge utile |
| Offre, demande, lot | Ce que je propose, ce que je veux, ce que je t'envoie |
| Moteur Flutter | Ce qui exécute le code Dart, indépendamment de l'écran |
| Service de premier plan | Code sans écran qu'Android laisse tourner s'il affiche une notification |
| Verrou de réveil | `WakeLock` : empêche le processeur de s'endormir pendant un échange |
| Identifiant éphémère | Identifiant aléatoire annoncé par un téléphone, remplacé toutes les 15 minutes |
| Canal Flutter | `MethodChannel` ou `EventChannel` : le passage entre Dart et Kotlin |
