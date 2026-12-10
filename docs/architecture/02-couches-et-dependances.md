# Couches et dépendances

Ce document explique qui a le droit d'appeler qui, et ce que devient une erreur en remontant les couches. Les règles
exactes sont dans [CLAUDE.md](../../CLAUDE.md), sections « Dependency rules », « Exceptions » et « Use case rules ».

## Qui appelle qui

```mermaid
flowchart LR
  app["application<br/>widgets, notifiers"]
  uc["usecases"]
  sv["services"]
  res["resources<br/>repositories"]
  gw["gateways"]
  core["core"]

  app -->|appelle| uc
  uc -->|appelle| sv
  uc -->|appelle| res
  uc -->|appelle| gw
  sv -->|appelle| res
  sv -->|appelle| gw
  sv -->|appelle| sv
  gw -. lit les types .-> res
  app -. lit les types, branche les providers .-> res
  app -. lit les types .-> gw

  app --> core
  uc --> core
  sv --> core
  res --> core
  gw --> core
```

En résumé :

| Couche | Peut appeler | Ne doit jamais appeler |
| ------------- | --------------------------------------------- | ------------------------------------------- |
| `application` | des use cases | un service, un repository, un gateway |
| `usecases` | des services, des repositories, des gateways | un autre use case |
| `services` | des repositories, des gateways, des services | un use case |
| `gateways` | les types de `resources` | un use case, un service |
| `core` | rien | tout le reste |

### Pourquoi l'application ne parle qu'aux use cases

Un écran ne doit pas savoir comment une donnée est stockée. S'il appelait directement `ContentRepository`, la règle
« recalculer le poids d'un contenu avant de l'enregistrer » devrait être répétée dans chaque écran qui enregistre. En
passant par `SaveContentUsecase`, la règle est écrite une fois, et aucun écran ne peut l'oublier.

L'application a quand même le droit de **lire les types** de l'infra : un widget affiche un `Content`, un formulaire
utilise `ContentType`. Elle peut aussi appeler les règles statiques d'une ressource, comme `SafeUrl.parse` dans un
validator : ce sont des fonctions pures, sans accès aux données.

### Pourquoi un use case n'appelle pas un autre use case

Si les use cases s'appelaient entre eux, on finirait avec des chaînes où personne ne sait plus qui gère quelle erreur,
ni qui journalise. Chaque use case est donc une feuille : l'application l'appelle, il fait son travail, il répond.

Quand deux use cases ont besoin de la même suite d'opérations, elle devient un **service**. Exemple :
`DeleteContentsService` supprime des contenus et les marque comme « déjà vus », pour qu'un pair ne puisse pas les faire
revenir. Il est appelé par trois use cases :

```mermaid
flowchart LR
  own["DeleteOwnContentUsecase<br/>l'utilisateur supprime son post"]
  limit["EnforceStorageLimitUsecase<br/>le stockage est plein"]
  trust["DeleteUntrustedContentsUsecase<br/>un domaine n'est plus de confiance"]
  svc["DeleteContentsService"]
  repo["ContentRepository.deleteManyAsSeen"]

  own --> svc
  limit --> svc
  trust --> svc
  svc --> repo
```

Le second service, `MergeReactionsService`, intègre un lot de réactions en respectant leurs plafonds.

### Pourquoi un use case peut lire toutes les données

Un use case du scope `feed` lit des contenus, des réactions et des signatures. C'est normal : le scope d'un use case est
son **métier**, pas les données qu'il touche. Interdire de lire une autre ressource forcerait à dupliquer les
repositories, ou à recoudre plusieurs lectures dans le use case. Quand une lecture a besoin de plusieurs tables, le
repository fait la jointure en SQL et renvoie une entité `Detailed` ou `Summary` (voir
[../repositories/](../repositories/)).

## Le cas particulier de l'échange

Le dialogue avec un pair, dans `lib/application/exchange/`, est le seul endroit où l'application touche un gateway
directement :

- `PassiveExchangeNotifier` écoute les flux de `PeerLinkGateway` (connexions, tentatives, arrêts) ;
- `ExchangeSession` reçoit le transport d'une connexion et utilise `ExchangeFrameCodecGateway` pour lire et écrire les
  trames.

La logique métier (quoi proposer, quoi choisir, quoi accepter) reste dans les use cases d'`exchange`. Ce qui est dans
l'application, c'est l'orchestration d'une conversation qui dure dans le temps. Voir [../exchange/](../exchange/).

## Les classes de base de `core/domain/`

| Classe | Fichier | À quoi elle sert |
| ------------------- | ------------------- | ------------------------------------------------------------------------- |
| `Usecase<P, F, V>` | `usecase.dart` | Une opération métier : `call(params)` rend `Future<Either<F, V>>` |
| `Service<P, F, V>` | `service.dart` | Même forme qu'un use case, mais appelée seulement par des use cases |
| `Params`, `NoParams` | `params.dart` | Classe mère des paramètres ; `NoParams` quand il n'y a rien à passer |
| `Either<L, R>` | `either.dart` | Un résultat : `Left` pour l'échec, `Right` pour le succès |
| `Entity` | `entity.dart` | Objet avec identité : `id`, `createdAt`, `updatedAt` |
| `ValueObject` | `value_object.dart` | Objet sans identité, égal à un autre s'il a les mêmes valeurs |
| `CursorPage<T>` | `cursor_page.dart` | Une page d'une liste paginée par curseur, et le curseur de la suivante |

```mermaid
classDiagram
  class Usecase~P, F, V~ {
    <<abstract>>
    +call(P params) Future
  }
  class Service~P, F, V~ {
    <<abstract>>
    +call(P params) Future
  }
  class Either~L, R~ {
    <<sealed>>
    +isFailure bool
    +isSuccess bool
    +left L?
    +right R?
    +fold(onFailure, onSuccess)
  }
  class Left~L, R~
  class Right~L, R~
  Either <|-- Left
  Either <|-- Right

  class SaveContentUsecase
  Usecase <|-- SaveContentUsecase
  class DeleteContentsService
  Service <|-- DeleteContentsService
```

Les trois paramètres de type d'un use case se lisent ainsi : `SaveContentUsecase extends Usecase<SaveContentParams,
SaveContentFailure, Content>` veut dire « prend un `SaveContentParams`, échoue avec un `SaveContentFailure`, réussit
avec un `Content` ».

Pourquoi la pagination par curseur et pas par `OFFSET` ? Pendant que tu fais défiler le fil, des contenus arrivent par
échange et les scores bougent. Avec un décalage, tu verrais des doublons ou des trous. Le curseur, lui, dit « après tel
élément ». Il est opaque : seul le repository qui l'a produit sait le relire.

## Les erreurs, de bas en haut

L'idée : **seule l'infrastructure lève des exceptions**. Dès qu'on remonte dans `logic/`, un échec devient une valeur.

```mermaid
flowchart BT
  sqlite["SQLite / drift<br/>SqliteException…"]
  guard["guardDrift<br/>ou guardSecureStorage"]
  repo["Repository<br/>lève DataException<br/>ou DatasourceException"]
  gwx["Gateway<br/>lève ses propres exceptions<br/>(ImageHostException…)"]
  uc["Use case / service<br/>catch -> Left(Failure)"]
  log["ErrorLogRepository.record<br/>pour l'imprévu"]
  notif["Notifier<br/>Failure -> message traduit"]
  widget["Widget<br/>snackbar, écran d'erreur"]

  sqlite --> guard --> repo --> uc
  gwx --> uc
  uc -. erreur imprévue .-> log
  uc -->|Either| notif --> widget
```

### Dans l'infrastructure

Un repository fait passer chaque méthode par `guardDrift` (ou `guardSecureStorage` pour le stockage chiffré). Ce garde
transforme les mille formes d'erreur de SQLite en une seule, `DatasourceException`. Les mappers lèvent `DataException`
quand une ligne lue est incohérente. Ainsi, un use case n'a que deux exceptions de stockage à connaître.

Un gateway lève ses propres exceptions, déclarées à côté de lui : `ImageHostException`, `PhotoPickerException`,
`MediaGalleryException`…

### Dans un use case

Un use case ne lève jamais. Il attrape tout et renvoie un `Left` avec une valeur de son enum d'échecs. Extrait réel de
`SaveContentUsecase` :

```dart
} on DatasourceException catch (error, stackTrace) {
  AppLogger.error('SaveContentUsecase', error, stackTrace);
  return const Left(SaveContentFailure.storageError);
} catch (error, stackTrace) {
  AppLogger.error('SaveContentUsecase', error, stackTrace);
  await _errorLogRepository.record(source: 'SaveContentUsecase', error: error, stackTrace: stackTrace);
  return const Left(SaveContentFailure.unknown);
}
```

Il y a deux sortes d'échecs :

- **Les échecs prévus** (`on DatasourceException`, `on ImageHostException`…) : on sait ce qui s'est passé, on renvoie
  un échec précis. On logue, mais on n'enregistre rien.
- **L'imprévu** (le dernier `catch`) : c'est un bug. On le logue, et on l'enregistre dans le journal des erreurs avec
  `ErrorLogRepository.record`. Cette méthode ne lève jamais : un échec du journal ne doit pas cacher l'erreur d'origine.

Pourquoi garder un journal en base ? Il n'y a pas de serveur pour recevoir les rapports de plantage : la seule trace
d'un bug survenu loin d'un ordinateur est celle que le téléphone garde lui-même. Pour l'instant, le journal est
seulement écrit : aucun écran ne l'affiche encore.

### Quand un use case appelle un service

Le use case traduit l'échec du service dans son propre enum. Extrait de `DeleteOwnContentUsecase` :

```dart
onFailure: (DeleteContentsFailure failure) => Left(switch (failure) {
  DeleteContentsFailure.storageError => DeleteOwnContentFailure.storageError,
  DeleteContentsFailure.unknown => DeleteOwnContentFailure.unknown,
}),
```

Le `switch` est exhaustif : si un jour le service ajoute un cas d'échec, le compilateur force chaque use case à décider
quoi en faire.

### Dans l'application

Le notifier transforme l'échec en message traduit. Les enums d'échec ne contiennent aucun texte : c'est l'application
qui choisit les mots, dans la langue de l'utilisateur (`ref.l10n` dans un notifier). Voir l'exemple complet dans
[05-parcours-d-une-action.md](05-parcours-d-une-action.md).

## Ce que ça apporte

- **Tester sans tout démarrer.** Un use case se teste avec une base en mémoire et de faux gateways (voir
  [03-interfaces.md](03-interfaces.md)).
- **Lire une signature et savoir ce qui peut mal tourner.** `Future<Either<SaveContentFailure, Content>>` dit tout ; un
  `Future<Content>` qui peut lever ne dit rien.
- **Changer une technologie sans toucher au métier.** Passer de Hive à drift n'a changé que `infra/resources/`.
