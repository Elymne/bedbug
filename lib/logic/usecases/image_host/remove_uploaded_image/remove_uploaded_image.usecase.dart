import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/usecase.dart';
import 'package:bedbug/core/logger/app_logger.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.drift.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.drift.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.params.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.service.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.config.dart';
import 'package:bedbug/logic/usecases/image_host/remove_uploaded_image/remove_uploaded_image.failure.dart';
import 'package:bedbug/logic/usecases/image_host/remove_uploaded_image/remove_uploaded_image.params.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [RemoveUploadedImageUsecase].
final removeUploadedImageUsecaseProvider = Provider<RemoveUploadedImageUsecase>((ref) {
  return RemoveUploadedImageUsecase(
    ref.read(imageHostRegistryProvider),
    ref.read(getUsableImageHostAccountServiceProvider),
    ref.read(uploadedImageRepositoryProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

/// Supprime de chez son hébergeur une photo que l'utilisateur retire du formulaire de création.
///
/// Une photo envoyée puis retirée ne doit pas rester en ligne : l'utilisateur a changé d'avis, elle ne sera jamais
/// publiée. Elle est supprimée tout de suite, sans attendre l'abandon du formulaire. Si l'hébergeur ne répond pas, ou
/// si le compte ne peut plus être utilisé, le retrait aboutit quand même pour l'utilisateur : l'envoi reste gardé sans
/// contenu, et la purge des images orphelines le supprimera une fois [unpublishedImageLifetime] passé.
class RemoveUploadedImageUsecase extends Usecase<RemoveUploadedImageParams, RemoveUploadedImageFailure, void> {
  /// Crée un [RemoveUploadedImageUsecase].
  RemoveUploadedImageUsecase(
    this._registry,
    this._getUsableAccountService,
    this._uploadedImageRepository,
    this._errorLogRepository,
  );

  /// Hébergeurs connus de l'app.
  final ImageHostRegistry _registry;

  /// Compte de l'utilisateur, avec un jeton d'accès renouvelé si besoin : l'hébergeur le demande pour supprimer.
  final GetUsableImageHostAccountService _getUsableAccountService;

  /// Repository des images envoyées chez un hébergeur.
  final UploadedImageRepository _uploadedImageRepository;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// N'oublie l'envoi qu'une fois la photo supprimée chez l'hébergeur : c'est sa seule trace.
  @override
  Future<Either<RemoveUploadedImageFailure, void>> call(RemoveUploadedImageParams params) async {
    try {
      final image = await _uploadedImageRepository.getById(params.uploadedImageId);
      if (image == null) {
        return const Right(null);
      }
      if (image.contentId != null) {
        return const Left(RemoveUploadedImageFailure.alreadyPublished);
      }
      final account = (await _getUsableAccountService(GetUsableImageHostAccountParams(kind: image.kind))).right;
      if (account == null) {
        // Laissée à la purge des images orphelines.
        return const Right(null);
      }
      try {
        await _registry.of(image.kind).delete(account, image.deleteHandle);
      } on ImageHostException catch (error, stackTrace) {
        // Laissée à la purge des images orphelines.
        AppLogger.error('RemoveUploadedImageUsecase', error, stackTrace);
        return const Right(null);
      }
      await _uploadedImageRepository.deleteMany([image.id]);
      return const Right(null);
    } on DataException catch (error, stackTrace) {
      AppLogger.error('RemoveUploadedImageUsecase', error, stackTrace);
      return const Left(RemoveUploadedImageFailure.invalidData);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('RemoveUploadedImageUsecase', error, stackTrace);
      return const Left(RemoveUploadedImageFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('RemoveUploadedImageUsecase', error, stackTrace);
      await _errorLogRepository.record(source: 'RemoveUploadedImageUsecase', error: error, stackTrace: stackTrace);
      return const Left(RemoveUploadedImageFailure.unknown);
    }
  }
}
