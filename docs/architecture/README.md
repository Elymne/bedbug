# L'architecture de BedBug

Ce document explique comment le code de BedBug est rangé, et pourquoi il l'est ainsi. Il se lit d'une traite. Chaque
partie renvoie vers un document plus détaillé, à lire seulement si tu veux creuser ce sujet.

Les règles elles-mêmes (nommage, style, ordre des fichiers) sont dans [CLAUDE.md](../../CLAUDE.md). Ici, on explique
l'idée qui est derrière, avec des exemples tirés du code.

| Sujet | Question | Document |
| ---------------------- | ------------------------------------------------------------ | -------------------------------------------------------------- |
| Organisation | Où ranger un fichier, et comment le nommer ? | [01-organisation.md](01-organisation.md) |
| Couches et dépendances | Qui a le droit d'appeler qui ? Que devient une erreur ? | [02-couches-et-dependances.md](02-couches-et-dependances.md) |
| Interfaces | Pourquoi une interface devant chaque repository et gateway ? | [03-interfaces.md](03-interfaces.md) |
| Librairies | À quoi sert chaque dépendance du `pubspec.yaml` ? | [04-librairies.md](04-librairies.md) |
| Parcours d'une action | Que se passe-t-il quand on appuie sur « Publier » ? | [05-parcours-d-une-action.md](05-parcours-d-une-action.md) |

## L'idée en une phrase

Le code est coupé en couches qui ne se parlent que dans un sens : l'écran demande, la logique métier décide, et
l'infrastructure lit ou écrit, sans qu'aucune couche ne connaisse les détails de celle d'en dessous.

## Pourquoi ce découpage

BedBug n'a pas de serveur. Tout ce qu'un serveur ferait d'habitude (choisir quoi garder, quoi envoyer, quoi supprimer)
se passe sur le téléphone. La logique métier est donc grosse, et elle doit pouvoir être testée sans radio, sans réseau
et sans écran.

D'où trois idées :

- **La logique métier ne connaît aucune technologie.** Un use case parle à un `ContentRepository`, pas à SQLite. Il
  parle à un `PeerLinkGateway`, pas au Bluetooth. On peut donc le tester avec une base en mémoire ou un faux gateway.
- **Les données sont rangées par ce qu'elles sont, la logique par ce qu'elle fait.** Les tables d'un contenu vivent dans
  `infra/resources/content/`, quel que soit l'écran qui s'en sert. Un use case vit dans le dossier de son métier
  (`feed`, `exchange`, `trust`…), et pioche librement dans toutes les données.
- **Les erreurs ne traversent pas les couches sous forme d'exceptions.** Seule l'infrastructure lève. À partir des use
  cases, un échec est une valeur typée qu'on est obligé de traiter.

## Les couches en un coup d'œil

```mermaid
flowchart TB
  subgraph application["application/ — Flutter, Riverpod, go_router"]
    widgets["screens / widgets"]
    notifiers["notifiers"]
    widgets --> notifiers
  end

  subgraph logic["logic/ — règles métier, sans technologie"]
    usecases["usecases/"]
    services["services/"]
    usecases --> services
  end

  subgraph infra["infra/ — accès aux données"]
    resources["resources/<br/>drift, shared_preferences, stockage chiffré"]
    gateways["gateways/<br/>HTTP, BLE, galerie, Imgur…"]
  end

  core["core/ — Either, Usecase, Service, Entity, logger"]

  notifiers --> usecases
  usecases --> resources
  usecases --> gateways
  services --> resources
  services --> gateways
  gateways -. types .-> resources

  application -.-> core
  logic -.-> core
  infra -.-> core
```

Les flèches pleines sont des appels. Les flèches en pointillés indiquent qu'on utilise seulement des types. `core` est
utilisé par tout le monde et ne dépend de rien.

## Où est le code

```text
lib/main.dart             démarrage : config, conteneur Riverpod, échange passif
lib/application/          écrans, widgets, notifiers, router, styles, traductions
lib/logic/usecases/       opérations métier, une par dossier
lib/logic/services/       morceaux de logique partagés par plusieurs use cases
lib/infra/resources/      données persistées : entités, repositories, tables drift
lib/infra/gateways/       sources externes : HTTP, BLE, galerie, hébergeur d'images
lib/core/                 classes de base et outils techniques
android/.../exchange/     radio Bluetooth en Kotlin (voir ../exchange/)
test/                     tests unitaires, d'intégration et de widgets
```

## Les autres parties de la documentation

- [../entites/](../entites/) : les entités et value objects un par un.
- [../repositories/](../repositories/) : chaque repository, ses requêtes et ses tables.
- [../usecases/](../usecases/) : chaque use case et ce qu'il garantit.
- [../vues/](../vues/) : les écrans, les widgets et leurs notifiers.
- [../exchange/](../exchange/) : l'échange de téléphone à téléphone, Kotlin compris.

## Vocabulaire

| Mot | Sens |
| ------------------ | --------------------------------------------------------------------------------------------- |
| Couche | Grand dossier de `lib/` avec ses propres droits : `application`, `logic`, `infra`, `core` |
| Scope de données | Famille de données rangées ensemble dans `infra/resources/` (`content`, `exchange`…) |
| Scope métier | Famille d'opérations rangées ensemble dans `logic/` (`feed`, `trust`, `storage`…) |
| Entité | Objet avec une identité (`id`), suivi dans le temps : un contenu, une réaction |
| Value object | Objet défini par ses seules valeurs, sans identité : des réglages, un dessin |
| Repository | Accès à des données que l'app garde chez elle (base, préférences, stockage chiffré) |
| Gateway | Accès à une source extérieure à l'app (réseau, Bluetooth, galerie, plugin natif) |
| Use case | Une opération métier complète, appelée par l'application |
| Service | Un « sous use case » : une suite d'opérations partagée par plusieurs use cases |
| Failure | Enum des échecs prévus d'un use case ou d'un service |
| Provider | Déclaration Riverpod qui fabrique un objet et ses dépendances |
| Notifier | Objet Riverpod qui porte un état et l'expose aux widgets |
