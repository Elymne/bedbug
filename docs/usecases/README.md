# La logique métier : use cases et services

Ce document explique comment BedBug range ses décisions métier : qui a le droit de faire quoi, dans quel ordre, et
comment une erreur remonte jusqu'à l'écran. Il se lit d'une traite. Chaque scope métier a ensuite son propre document,
à lire quand tu dois toucher à ce scope.

| Scope métier | Question | Document |
| ------------ | ---------------------------------------------------------------- | -------------------------------------------- |
| Services | Quelles suites d'opérations sont partagées entre use cases ? | [services.md](services.md) |
| Content | Comment un contenu est publié, chargé, supprimé ? | [01-content.md](01-content.md) |
| Feed | Comment le fil et la recherche sont construits et classés ? | [02-feed.md](02-feed.md) |
| Reaction | Comment une réaction est enregistrée sans dépasser ses plafonds ? | [03-reaction.md](03-reaction.md) |
| Comment | Que reste-t-il des commentaires ? | [04-comment.md](04-comment.md) |
| Signature | Comment le profil local est validé, et les auteurs retrouvés ? | [05-signature.md](05-signature.md) |
| Settings | Où vivent les réglages personnels ? | [06-settings.md](06-settings.md) |
| Storage | Comment le téléphone ne se remplit jamais ? | [07-storage.md](07-storage.md) |
| Trust | Qui décide des domaines que l'app peut contacter ? | [08-trust.md](08-trust.md) |
| Image host | Comment une photo part chez Imgur, et comment elle en repart ? | [09-image-host.md](09-image-host.md) |
| Exchange | Que décide le Dart pendant un échange BLE ? | [10-exchange.md](10-exchange.md) |
| Guide | Comment écrire un nouveau use case, pas à pas ? | [11-nouveau-usecase.md](11-nouveau-usecase.md) |

Les entités sont décrites dans [`../entites/`](../entites/), les repositories dans
[`../repositories/`](../repositories/), l'architecture générale dans [`../architecture/`](../architecture/) et les
règles de code dans [`../../CLAUDE.md`](../../CLAUDE.md). Ce document ne les répète pas.

## L'idée en une phrase

Toute décision métier passe par un **use case** : une classe, une seule opération, qui ne lève jamais d'exception et
retourne soit un échec typé, soit un résultat.

## Use case, service : pourquoi deux mots

Un **use case** répond à un besoin de l'application : « publier ce contenu », « charger la page suivante du fil »,
« importer ce que le pair m'a envoyé ». Seule la couche `application` (notifiers, session d'échange) l'appelle.

Un **service** est un « sous use case ». Il existe parce que certaines suites d'opérations reviennent dans plusieurs
use cases, et qu'un use case n'a pas le droit d'en appeler un autre. Exemple : supprimer un contenu, c'est aussi
supprimer ses réactions, ses traces d'affichage, et le mémoriser comme déjà vu. L'utilisateur qui supprime son post,
le nettoyage du stockage et le filtre de confiance font tous les trois cette même suppression. Elle est donc écrite
une seule fois, dans `DeleteContentsService`.

Pourquoi interdire qu'un use case en appelle un autre ? Parce qu'un use case porte son propre contrat d'échecs, pensé
pour l'écran qui l'appelle. Les empiler mélangerait ces contrats, et rendrait les dépendances circulaires possibles.
Un service, lui, n'est appelé que par des use cases : chaque use case traduit les échecs du service dans les siens.

Il y a aujourd'hui **2 services** et **52 use cases**, répartis en 10 scopes métier.

```text
lib/logic/
  services/
    content/delete_contents/      supprimer des contenus et tout ce qui s'y rattache
    reaction/merge_reactions/     intégrer un lot de réactions dans leurs plafonds
  usecases/
    comment/  content/  exchange/  feed/  image_host/
    reaction/ settings/ signature/ storage/ trust/
```

Une règle pure et synchrone sur une seule ressource (valider un pseudo, normaliser un flair, évaluer une URL) n'est
**ni** un use case ni un service : c'est une méthode statique de l'entité ou du value object (`Signature.isValidPseudo`,
`UrlTrustPolicy.evaluate`). Les use cases s'en servent ; les formulaires aussi, avant même que l'objet existe.

## Vue d'ensemble

Les flèches vont toujours dans le même sens : l'application appelle les use cases, qui appellent les services, les
repositories et les gateways. Rien ne remonte.

```mermaid
flowchart LR
  subgraph usecases["Use cases (par scope métier)"]
    content[content]
    feed[feed]
    reaction[reaction]
    comment[comment]
    signature[signature]
    settings[settings]
    storage[storage]
    trust[trust]
    imagehost[image_host]
    exchange[exchange]
  end

  subgraph services["Services"]
    del[DeleteContentsService]
    merge[MergeReactionsService]
  end

  subgraph repos["Repositories"]
    contentRepo[ContentRepository]
    reactionRepo[ReactionRepository]
    commentRepo[CommentRepository]
    seenRepo[SeenContentRepository]
    viewedRepo[ViewedContentRepository]
    draftRepo[DrawingDraftRepository]
    sigRepo[SignatureRepository]
    settingsRepo[UserSettingsRepository]
    storageRepo[StorageRepository]
    trustRepo[TrustSettingsRepository]
    accountRepo[ImageHostAccountRepository]
    uploadRepo[UploadedImageRepository]
    markerRepo[InstallMarkerRepository]
    logRepo[ExchangeLogRepository]
    errRepo[ErrorLogRepository]
  end

  subgraph gateways["Gateways"]
    og[OgMetadataGateway]
    http[MediaHttpGateway]
    gallery[MediaGalleryGateway]
    picker[PhotoPickerGateway]
    sanitizer[ImageSanitizerGateway]
    host[ImageHostRegistry / ImageHostGateway]
    psl[PublicSuffixGateway]
    codec[ExchangeCodecGateway]
    peer[PeerLinkGateway]
  end

  content --> del
  storage --> del
  trust --> del
  reaction --> merge
  exchange --> merge

  del --> contentRepo
  merge --> reactionRepo

  content --> contentRepo & uploadRepo & draftRepo & og & http & gallery
  feed --> contentRepo & viewedRepo
  reaction --> reactionRepo
  comment --> commentRepo
  signature --> sigRepo
  settings --> settingsRepo
  storage --> contentRepo & storageRepo
  trust --> contentRepo & trustRepo & psl
  imagehost --> host & accountRepo & uploadRepo & markerRepo & picker & sanitizer
  exchange --> contentRepo & reactionRepo & seenRepo & sigRepo & logRepo & codec & peer
```

`ErrorLogRepository` n'est pas relié pour ne pas surcharger le schéma : **tous** les use cases et services le
reçoivent (voir plus bas).

## Anatomie d'un dossier

Un use case occupe un dossier à son nom, dans son scope métier. Un service suit exactement la même forme, dans
`lib/logic/services/`.

```text
lib/logic/usecases/content/fetch_media/
  fetch_media.usecase.dart   provider + use case + helpers privés
  fetch_media.params.dart    FetchMediaParams (absent si NoParams)
  fetch_media.failure.dart   enum FetchMediaFailure
  fetch_media.config.dart    constantes publiques : maxMediaRedirects, maxImageBytes
  fetch_media.result.dart    FetchedMedia, type retourné par ce seul use case
```

| Fichier | Quand il existe | Pourquoi il est à part |
| -------------- | ---------------------------------------------------------- | ------------------------------------------------------------------------- |
| `.usecase.dart` | Toujours | Le provider juste avant la classe : on lit d'un coup comment elle est câblée |
| `.params.dart` | Quand le use case prend une entrée | Les params sont un contrat d'appel, importé par le notifier |
| `.failure.dart` | Toujours | Le notifier fait un `switch` exhaustif dessus, sans importer le use case |
| `.config.dart` | Quand une constante doit être lue ailleurs (tests, UI) | Les constantes publiques ne vivent jamais dans le fichier du use case |
| `.result.dart` | Quand le type retourné n'existe que pour ce use case | Évite de créer une « fausse » ressource dans `infra/resources/` |

Les règles exactes de nommage et d'ordre sont dans [`../../CLAUDE.md`](../../CLAUDE.md), section « Use cases ».

## Either et failures typées

Les classes de base sont minuscules :
[`usecase.dart`](../../lib/core/domain/usecase.dart), [`service.dart`](../../lib/core/domain/service.dart),
[`either.dart`](../../lib/core/domain/either.dart), [`params.dart`](../../lib/core/domain/params.dart).

```dart
abstract class Usecase<P extends Params, F, V> {
  Future<Either<F, V>> call(P params);
}
```

- `P` : les paramètres, ou `NoParams`.
- `F` : l'enum des échecs du use case.
- `V` : le résultat en cas de succès (`void`, une entité, un `CursorPage`, un type `.result.dart`…).

`Either` est un `sealed class` à deux cas : `Left` (échec) et `Right` (succès). Le notifier choisit comment le lire :

```dart
// Le cas le plus courant : traduire chaque échec en message localisé.
return result.fold(
  onFailure: (DeleteOwnContentFailure failure) {
    return switch (failure) {
      DeleteOwnContentFailure.notFound => ref.l10n.deleteContentNotFound,
      DeleteOwnContentFailure.notOwned => ref.l10n.deleteContentNotOwned,
      DeleteOwnContentFailure.storageError => ref.l10n.homeGetContentsStorageError,
      DeleteOwnContentFailure.unknown => ref.l10n.deleteContentError,
    };
  },
  onSuccess: (_) { ... },
);

// Quand l'échec n'intéresse pas l'appelant : `.right` vaut null en cas d'échec.
final removedContents = (await _enforceStorageLimitUsecase(const NoParams())).right ?? 0;
```

Pourquoi un enum plutôt qu'une exception ? Parce que le `switch` est exhaustif : ajouter un échec casse la compilation
de chaque notifier qui l'ignore. L'écran ne peut pas oublier un cas.

Les échecs suivent presque toujours le même vocabulaire :

| Échec | Sens | Origine habituelle |
| ------------------ | ---------------------------------------------------- | ------------------------------------------- |
| `invalidData` | Une donnée lue en base est corrompue | `DataException` d'un repository |
| `storageError` | Le stockage a échoué | `DatasourceException` d'un repository |
| `unknown` | Rien de prévu : un bug | le `catch` final |
| métier (`notOwned`, `invalidLimit`, `publicSuffix`…) | Une règle a refusé l'opération | une garde du use case |

Certains use cases n'ont pas `unknown` et rangent l'imprévu dans un échec existant (`FetchMediaFailure.unavailable`,
`StartPeerLinkFailure.unavailable`, `SaveMediaToGalleryFailure.saveError`) : pour l'écran, la réaction est la même.

## Le catch-all journalisé

Seuls les repositories et les gateways lèvent des exceptions. Un use case les attrape toutes et les transforme en
`Left`. Il le fait en trois étages :

1. `on XException` : les erreurs prévues (stockage, réseau, refus d'un hébergeur). Elles sont affichées dans la
   console avec `AppLogger.error`, puis traduites en échec.
2. `catch (error, stackTrace)` : tout le reste, c'est-à-dire un bug. En plus de `AppLogger.error`, l'erreur est
   écrite dans le journal des erreurs avec `_errorLogRepository.record(...)`.
3. Le `return Left(...unknown)`.

Pourquoi deux traces ? `AppLogger` n'écrit que dans la console de développement : elle disparaît quand l'app est
fermée. `ErrorLogRepository` garde l'erreur sur le téléphone (200 traces au plus, voir
[`error_log.config.dart`](../../lib/infra/resources/error_log/error_log/error_log.config.dart)) pour qu'on puisse
comprendre après coup un bug survenu en poche, pendant un échange passif. `record` ne lève jamais : c'est le
dernier filet, plus rien ne rattraperait une nouvelle erreur.

Les erreurs prévues ne sont pas enregistrées dans le journal : une coupure réseau n'est pas un bug, et le journal
doit rester lisible.

## Un exemple réel complet : `DeleteOwnContentUsecase`

Ce use case montre tout en vingt lignes : gardes métier, appel d'un service, traduction de ses échecs, catch-all.
Source :
[`delete_own_content.usecase.dart`](../../lib/logic/usecases/content/delete_own_content/delete_own_content.usecase.dart).

```dart
// 1. Le provider, juste avant la classe. Les dépendances sont lues avec ref.read, jamais ref.watch.
final deleteOwnContentUsecaseProvider = Provider<DeleteOwnContentUsecase>((ref) {
  return DeleteOwnContentUsecase(
    ref.read(contentRepositoryProvider),
    ref.read(deleteContentsServiceProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

class DeleteOwnContentUsecase extends Usecase<DeleteOwnContentParams, DeleteOwnContentFailure, void> {
  DeleteOwnContentUsecase(this._contentRepository, this._deleteContentsService, this._errorLogRepository);

  final ContentRepository _contentRepository;
  final DeleteContentsService _deleteContentsService;
  final ErrorLogRepository _errorLogRepository;

  @override
  Future<Either<DeleteOwnContentFailure, void>> call(DeleteOwnContentParams params) async {
    try {
      // 2. Gardes métier : des retours anticipés, jamais de else.
      final content = await _contentRepository.getById(params.contentId);
      if (content == null) {
        return const Left(DeleteOwnContentFailure.notFound);
      }
      if (!content.isOwned) {
        return const Left(DeleteOwnContentFailure.notOwned); // un contenu reçu ne se supprime pas à la main
      }

      // 3. Le service fait la suppression complète ; ses échecs sont traduits dans ceux du use case.
      final result = await _deleteContentsService(DeleteContentsParams(contentIds: [content.id]));
      return result.fold<Either<DeleteOwnContentFailure, void>>(
        onFailure: (DeleteContentsFailure failure) => Left(switch (failure) {
          DeleteContentsFailure.storageError => DeleteOwnContentFailure.storageError,
          DeleteContentsFailure.unknown => DeleteOwnContentFailure.unknown,
        }),
        onSuccess: (_) => const Right(null),
      );
    // 4. Erreurs prévues : console seulement.
    } on DataException catch (error, stackTrace) {
      AppLogger.error('DeleteOwnContentUsecase', error, stackTrace);
      return const Left(DeleteOwnContentFailure.storageError);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('DeleteOwnContentUsecase', error, stackTrace);
      return const Left(DeleteOwnContentFailure.storageError);
    // 5. Le reste est un bug : console et journal sur l'appareil.
    } catch (error, stackTrace) {
      AppLogger.error('DeleteOwnContentUsecase', error, stackTrace);
      await _errorLogRepository.record(source: 'DeleteOwnContentUsecase', error: error, stackTrace: stackTrace);
      return const Left(DeleteOwnContentFailure.unknown);
    }
  }
}
```

Côté application, `DeleteContentButtonNotifier` l'appelle, affiche le message de l'échec, ou rafraîchit le fil et
lance en tâche de fond `PurgeOrphanHostedImagesUsecase` pour retirer les photos du post chez l'hébergeur.

## Qui appelle quoi

Une poignée de points d'entrée côté application déclenchent la plupart des use cases. Les connaître aide à comprendre
dans quel ordre les choses arrivent.

| Point d'entrée | Moment | Use cases appelés, dans l'ordre |
| ------------------------------- | ---------------------------- | -------------------------------------------------------------------------------- |
| `SplashNotifier` | Démarrage | `DeleteUntrustedContents`, `ForgetPreviousInstallAccounts`, puis `PurgeOrphanHostedImages` sans l'attendre |
| `ExchangeSession` | Pendant un échange | `BuildExchangeOffer`, `SelectFromExchangeOffer`, `BuildExchangeBundle`, `ImportExchangeBundle` |
| `PassiveExchangeNotifier` | Après chaque échange | `DeleteUntrustedContents`, `RecalculateBroadcastScores`, `RecalculateDisplayScores`, `RecalculateSurvivalScores`, `EnforceStorageLimit`, `SaveExchangeLog` |
| `StorageSectionNotifier` | Nouvelle limite de stockage | `SaveStorageLimit`, `RecalculateSurvivalScores`, `EnforceStorageLimit` |
| `TrustSettingsNotifier` | Modification des listes | `ParseDomainRule`, `SaveTrustSettings`, `DeleteUntrustedContents` |

Le détail de chaque appelant est donné use case par use case dans les documents de scope.

## Vocabulaire

| Mot | Sens |
| ---------------- | ---------------------------------------------------------------------------------- |
| Use case | Opération métier appelée par l'application, une classe par opération |
| Service | Suite d'opérations partagée par plusieurs use cases, jamais appelée par l'application |
| Failure | Enum des échecs prévus d'un use case ou d'un service |
| `Either` | Résultat : `Left` (échec) ou `Right` (succès) |
| `NoParams` | Paramètres vides |
| Catch-all | Le `catch` final d'un use case, qui journalise l'imprévu |
| `CursorPage` | Une page de liste et le curseur opaque de la suivante |
| Contenu possédé | Contenu créé sur ce téléphone (`ContentOrigin.owned`) |
| Déjà vu | Contenu reçu ou supprimé, mémorisé 30 jours pour ne pas être retéléchargé |
| Vu (affiché) | Contenu passé à l'écran, qui ne compte plus comme nouveau dans le fil |
