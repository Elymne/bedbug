# Documentation de BedBug

BedBug est un réseau social local, sans serveur : les contenus passent de téléphone à téléphone, en Bluetooth Low
Energy, quand deux personnes se croisent. Cette documentation explique comment l'application est construite, de la
base de données jusqu'à la radio.

Elle se lit dans l'ordre du sommaire si tu découvres le projet, ou partie par partie si tu cherches un point précis.
Chaque partie commence par un `README.md` qui résume l'essentiel et renvoie vers les documents détaillés.

Les règles de code (nommage, style, conventions Riverpod, drift, reactive_forms…) restent dans
[`CLAUDE.md`](../CLAUDE.md) : la documentation les explique, mais c'est ce fichier qui fait foi.

## Sommaire

| # | Partie | Question | Point d'entrée |
| - | ------------------------------------ | ------------------------------------------------------------------- | ---------------------------------------------- |
| 1 | Architecture | Comment le code est-il rangé, et qui a le droit d'appeler qui ? | [architecture/](architecture/README.md) |
| 2 | Entités et value objects | Quelles données manipule l'app, et quelles règles portent-elles ? | [entites/](entites/README.md) |
| 3 | Repositories et persistance | Comment ces données sont-elles stockées et relues ? | [repositories/](repositories/README.md) |
| 4 | Use cases et services | Quelles opérations métier existent, et pourquoi ? | [usecases/](usecases/README.md) |
| 5 | Vues | Que voit l'utilisateur, et comment l'interface suit l'état ? | [vues/](vues/README.md) |
| 6 | Échange, service Android et BLE | Comment deux téléphones se trouvent-ils et s'échangent-ils des posts ? | [exchange/](exchange/README.md) |

```mermaid
flowchart TB
    vues["5 · Vues<br/>écrans, widgets, notifiers"]
    usecases["4 · Use cases et services<br/>logique métier"]
    repositories["3 · Repositories<br/>drift, SQLite, stockage chiffré"]
    entites["2 · Entités<br/>modèle de données"]
    exchange["6 · Échange<br/>session Dart, pont, Kotlin, BLE"]

    vues --> usecases
    usecases --> repositories
    repositories --> entites
    vues --> exchange
    exchange --> usecases

    architecture["1 · Architecture : le cadre de toutes les autres parties"]
```

## Détail des parties

### 1. Architecture

- [Organisation des fichiers](architecture/01-organisation.md) : l'arborescence de `lib/` et les suffixes de fichiers.
- [Couches et dépendances](architecture/02-couches-et-dependances.md) : qui appelle qui, `Either`, le trajet d'une
  erreur.
- [Interfaces](architecture/03-interfaces.md) : repositories, gateways, injection par providers, faux pour les tests.
- [Librairies](architecture/04-librairies.md) : chaque dépendance du `pubspec.yaml` et son usage.
- [Parcours d'une action](architecture/05-parcours-d-une-action.md) : publier puis supprimer un post, de bout en bout.

### 2. Entités et value objects

- [Contenus](entites/01-content-contenus.md), [dessins](entites/02-content-dessins.md),
  [réactions et commentaires](entites/03-content-reactions.md), [traces de lecture](entites/04-content-traces.md),
  [stockage et confiance](entites/05-content-reglages.md)
- [Signature](entites/06-signature.md), [URL sûre](entites/07-url.md), [réglages](entites/08-settings.md),
  [hébergeurs d'images](entites/09-image-host.md), [journal d'échange](entites/10-exchange.md),
  [journal d'erreurs](entites/11-error-log.md)

### 3. Repositories et persistance

- [La base](repositories/01-base.md) : `AppDatabase`, schéma, convertisseurs, `guardDrift`, migrations.
- Par scope : [content](repositories/02-content.md), [signature](repositories/03-signature.md),
  [settings](repositories/04-settings.md), [exchange](repositories/05-exchange.md),
  [error log](repositories/06-error-log.md), [image host](repositories/07-image-host.md)
- [Autres stockages](repositories/08-autres-stockages.md), [tests](repositories/09-tests.md),
  [ajouter une table](repositories/10-ajouter-une-table.md)

### 4. Use cases et services

- [Services](usecases/services.md) : les « sous use cases » partagés.
- Par scope : [content](usecases/01-content.md), [feed](usecases/02-feed.md), [reaction](usecases/03-reaction.md),
  [comment](usecases/04-comment.md), [signature](usecases/05-signature.md), [settings](usecases/06-settings.md),
  [storage](usecases/07-storage.md), [trust](usecases/08-trust.md), [image host](usecases/09-image-host.md),
  [exchange](usecases/10-exchange.md)
- [Écrire un nouveau use case](usecases/11-nouveau-usecase.md)

### 5. Vues

- [Navigation et démarrage](vues/01-navigation.md)
- Écrans : [accueil](vues/02-accueil.md), [détail d'un contenu](vues/03-detail-contenu.md),
  [création](vues/04-creation.md), [dessin](vues/05-dessin.md), [échange](vues/06-echange.md),
  [recherche](vues/07-recherche.md), [signature](vues/08-signature.md), [paramètres](vues/09-parametres.md),
  [pages de choix](vues/10-pages-de-choix.md)
- [Notifiers globaux](vues/11-notifiers-globaux.md), [widgets partagés](vues/12-widgets-partages.md),
  [design system](vues/13-design-system.md), [ajouter un écran](vues/14-ajouter-un-ecran.md)

### 6. Échange, service Android et BLE

Le récit complet « Alice croise Bob » est dans le [README de la partie](exchange/README.md).

- Côté système : [Android et service de premier plan](exchange/01-android.md), [découverte](exchange/02-decouverte.md),
  [connexion](exchange/03-connexion.md)
- Côté Dart : [session](exchange/04-session.md), [contenus échangés](exchange/05-contenus.md),
  [pont Dart ↔ Kotlin](exchange/07-pont.md), [tests et pannes](exchange/06-tests-et-pannes.md)
- [Plongée dans le code Kotlin](exchange/kotlin/README.md) : [manifeste et Gradle](exchange/kotlin/01-manifeste-et-gradle.md),
  [`MainActivity`](exchange/kotlin/02-main-activity.md), [`ExchangeService`](exchange/kotlin/03-exchange-service.md),
  [`SharedFlutterEngine`](exchange/kotlin/04-shared-flutter-engine.md),
  [`ExchangeChannels`](exchange/kotlin/05-exchange-channels.md),
  [`ExchangePermissions`](exchange/kotlin/06-exchange-permissions.md),
  [`ExchangeRadio`](exchange/kotlin/07-exchange-radio.md), [`BleDiscovery`](exchange/kotlin/08-ble-discovery.md),
  [`PeerConnection`](exchange/kotlin/09-peer-connection.md), [`LinkTuner`](exchange/kotlin/10-link-tuner.md)
