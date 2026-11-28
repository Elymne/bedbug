import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/core/domain/usecase.dart';
import 'package:bedbug/core/logger/app_logger.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.drift.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.drift.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.config.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [PurgeOrphanHostedImagesUsecase].
final purgeOrphanHostedImagesUsecaseProvider = Provider<PurgeOrphanHostedImagesUsecase>((ref) {
  return PurgeOrphanHostedImagesUsecase(
    ref.read(imageHostRegistryProvider),
    ref.read(uploadedImageRepositoryProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

/// Supprime chez leur hébergeur les images qui ne servent plus, puis oublie leur envoi.
///
/// Une image publiée doit disparaître de chez l'hébergeur quand son post disparaît, quelle que soit la raison :
/// suppression par l'utilisateur, limite de stockage, domaine non fiable, vidage des contenus. Plutôt que de modifier
/// chacune de ces suppressions, ce use case rattrape après coup tous les envois orphelins : ceux dont le contenu
/// n'existe plus, et ceux jamais publiés depuis [unpublishedImageLifetime]. La suppression chez l'hébergeur demande
/// le réseau et peut échouer : un envoi n'est oublié qu'une fois son image supprimée, et le use case est relancé à
/// chaque démarrage jusqu'à ce que tout soit parti.
///
/// Retourne le nombre d'images supprimées.
class PurgeOrphanHostedImagesUsecase extends Usecase<NoParams, PurgeOrphanHostedImagesFailure, int> {
  /// Crée un [PurgeOrphanHostedImagesUsecase].
  PurgeOrphanHostedImagesUsecase(this._registry, this._uploadedImageRepository, this._errorLogRepository);

  /// Hébergeurs connus de l'app.
  final ImageHostRegistry _registry;

  /// Repository des images envoyées chez un hébergeur.
  final UploadedImageRepository _uploadedImageRepository;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// Supprime les images une à une : l'hébergeur ne propose pas de suppression groupée. Un hébergeur injoignable ou
  /// saturé est laissé de côté pour cette fois, ses autres images échoueraient de la même façon. Les envois oubliés
  /// le sont en une seule requête, à la fin.
  @override
  Future<Either<PurgeOrphanHostedImagesFailure, int>> call(NoParams params) async {
    try {
      final orphans = await _uploadedImageRepository.getOrphans(DateTime.now().subtract(unpublishedImageLifetime));
      final deletedIds = <String>[];
      final skippedKinds = <ImageHostKind>{};
      for (final orphan in orphans) {
        final gateway = _registry.of(orphan.kind);
        if (skippedKinds.contains(orphan.kind) || !gateway.isAvailable()) {
          continue;
        }
        try {
          await gateway.delete(orphan.deleteHandle);
          deletedIds.add(orphan.id);
        } on ImageHostException catch (error, stackTrace) {
          AppLogger.error('PurgeOrphanHostedImagesUsecase', error, stackTrace);
          if (error.reason == ImageHostErrorReason.network || error.reason == ImageHostErrorReason.rateLimited) {
            skippedKinds.add(orphan.kind);
          }
        }
      }
      await _uploadedImageRepository.deleteMany(deletedIds);
      return Right(deletedIds.length);
    } on DataException catch (error, stackTrace) {
      AppLogger.error('PurgeOrphanHostedImagesUsecase', error, stackTrace);
      return const Left(PurgeOrphanHostedImagesFailure.invalidData);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('PurgeOrphanHostedImagesUsecase', error, stackTrace);
      return const Left(PurgeOrphanHostedImagesFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('PurgeOrphanHostedImagesUsecase', error, stackTrace);
      await _errorLogRepository.record(source: 'PurgeOrphanHostedImagesUsecase', error: error, stackTrace: stackTrace);
      return const Left(PurgeOrphanHostedImagesFailure.unknown);
    }
  }
}
