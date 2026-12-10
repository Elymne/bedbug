import 'dart:typed_data';

import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/usecase.dart';
import 'package:bedbug/core/extensions/string_uuid_x.dart';
import 'package:bedbug/core/logger/app_logger.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.gateway.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.exception.dart';
import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.gateway.dart';
import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.gateway.flutter_image_compress.dart';
import 'package:bedbug/infra/gateways/media/photo_picker/photo_picker.exception.dart';
import 'package:bedbug/infra/gateways/media/photo_picker/photo_picker.gateway.dart';
import 'package:bedbug/infra/gateways/media/photo_picker/photo_picker.gateway.image_picker.dart';
import 'package:bedbug/infra/resources/content/content/media_file_format.enum.dart';
import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.drift.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.drift.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.failure.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.params.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.service.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.failure.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.params.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [UploadImageUsecase].
final uploadImageUsecaseProvider = Provider<UploadImageUsecase>((ref) {
  return UploadImageUsecase(
    ref.read(imageHostRegistryProvider),
    ref.read(imageHostAccountRepositoryProvider),
    ref.read(getUsableImageHostAccountServiceProvider),
    ref.read(photoPickerGatewayProvider),
    ref.read(imageSanitizerGatewayProvider),
    ref.read(uploadedImageRepositoryProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

/// Fait choisir une photo à l'utilisateur, la nettoie, puis l'envoie chez son hébergeur depuis son propre compte.
///
/// L'app ne transporte que des adresses : une photo publiée doit être en ligne chez un hébergeur reconnu, qui la
/// stocke, la modère et en répond, et elle doit partir du compte de son auteur, pas d'un compte de l'app. Avant de
/// quitter l'appareil, elle est réencodée sans ses métadonnées (position GPS, appareil) et réduite. L'envoi est gardé
/// sur l'appareil, sans contenu, jusqu'à la publication : sans cette trace, une photo abandonnée resterait en ligne.
///
/// Retourne l'envoi, dont l'adresse va dans le formulaire.
class UploadImageUsecase extends Usecase<UploadImageParams, UploadImageFailure, UploadedImage> {
  /// Crée un [UploadImageUsecase].
  UploadImageUsecase(
    this._registry,
    this._accountRepository,
    this._getUsableAccountService,
    this._photoPickerGateway,
    this._imageSanitizerGateway,
    this._uploadedImageRepository,
    this._errorLogRepository,
  );

  /// Hébergeurs connus de l'app.
  final ImageHostRegistry _registry;

  /// Repository des comptes d'hébergeur, gardés chiffrés.
  final ImageHostAccountRepository _accountRepository;

  /// Compte de l'utilisateur, avec un jeton d'accès renouvelé si besoin.
  final GetUsableImageHostAccountService _getUsableAccountService;

  /// Galerie du téléphone.
  final PhotoPickerGateway _photoPickerGateway;

  /// Nettoyage des photos avant diffusion.
  final ImageSanitizerGateway _imageSanitizerGateway;

  /// Repository des images envoyées chez un hébergeur.
  final UploadedImageRepository _uploadedImageRepository;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// Vérifie le compte avant d'ouvrir la galerie : l'utilisateur n'a pas à choisir une photo qui ne pourra pas
  /// partir. Le compte est relu après le choix de la photo : l'utilisateur a pu rester assez longtemps dans la galerie
  /// pour que le jeton d'accès expire entre-temps.
  @override
  Future<Either<UploadImageFailure, UploadedImage>> call(UploadImageParams params) async {
    try {
      final serviceParams = GetUsableImageHostAccountParams(kind: params.kind);
      if ((await _getUsableAccountService(serviceParams)).left case final failure?) {
        return Left(_failureOf(failure));
      }

      final picked = await _photoPickerGateway.pick();
      if (picked == null) {
        return const Left(UploadImageFailure.cancelled);
      }
      final prepared = await _prepare(picked);
      if (prepared == null) {
        return const Left(UploadImageFailure.unreadableImage);
      }

      final usable = await _getUsableAccountService(serviceParams);
      if (usable.left case final failure?) {
        return Left(_failureOf(failure));
      }
      final account = usable.right!;
      final gateway = _registry.of(params.kind);
      final HostedImage hosted;
      try {
        hosted = await gateway.upload(account, prepared.bytes, prepared.format);
      } on ImageHostException catch (error) {
        if (error.reason == ImageHostErrorReason.unauthorized) {
          await _expire(account);
        }
        rethrow;
      }
      return await _keep(gateway, account, hosted);
    } on PhotoPickerException catch (error, stackTrace) {
      AppLogger.error('UploadImageUsecase', error, stackTrace);
      return Left(error.isAccessDenied ? UploadImageFailure.accessDenied : UploadImageFailure.unreadableImage);
    } on ImageSanitizerException catch (error, stackTrace) {
      AppLogger.error('UploadImageUsecase', error, stackTrace);
      return const Left(UploadImageFailure.unreadableImage);
    } on ImageHostException catch (error, stackTrace) {
      AppLogger.error('UploadImageUsecase', error, stackTrace);
      return Left(switch (error.reason) {
        ImageHostErrorReason.unauthorized => UploadImageFailure.reconnectionRequired,
        ImageHostErrorReason.network => UploadImageFailure.network,
        ImageHostErrorReason.rateLimited => UploadImageFailure.rateLimited,
        ImageHostErrorReason.rejected => UploadImageFailure.rejected,
        ImageHostErrorReason.cancelled => UploadImageFailure.hostError,
        ImageHostErrorReason.unknown => UploadImageFailure.hostError,
      });
    } on DataException catch (error, stackTrace) {
      AppLogger.error('UploadImageUsecase', error, stackTrace);
      return const Left(UploadImageFailure.storageError);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('UploadImageUsecase', error, stackTrace);
      return const Left(UploadImageFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('UploadImageUsecase', error, stackTrace);
      await _errorLogRepository.record(source: 'UploadImageUsecase', error: error, stackTrace: stackTrace);
      return const Left(UploadImageFailure.unknown);
    }
  }

  /// Traduit l'échec [failure] de la lecture du compte en échec de l'envoi.
  ///
  /// - [failure] : échec rendu par le [GetUsableImageHostAccountService].
  UploadImageFailure _failureOf(GetUsableImageHostAccountFailure failure) {
    return switch (failure) {
      GetUsableImageHostAccountFailure.unavailable => UploadImageFailure.unavailable,
      GetUsableImageHostAccountFailure.notConnected => UploadImageFailure.notConnected,
      GetUsableImageHostAccountFailure.reconnectionRequired => UploadImageFailure.reconnectionRequired,
      GetUsableImageHostAccountFailure.network => UploadImageFailure.network,
      GetUsableImageHostAccountFailure.rateLimited => UploadImageFailure.rateLimited,
      GetUsableImageHostAccountFailure.hostError => UploadImageFailure.hostError,
      GetUsableImageHostAccountFailure.invalidData => UploadImageFailure.storageError,
      GetUsableImageHostAccountFailure.storageError => UploadImageFailure.storageError,
      GetUsableImageHostAccountFailure.unknown => UploadImageFailure.unknown,
    };
  }

  /// Marque [account] comme expiré : l'hébergeur vient de refuser son jeton, avant la date prévue.
  ///
  /// Le compte est gardé, pour que les réglages affichent son pseudo et proposent de se reconnecter, mais l'app ne
  /// s'en sert plus. Si le stockage échoue, l'erreur est seulement journalisée : l'utilisateur doit quand même
  /// apprendre qu'il faut se reconnecter.
  ///
  /// - [account] : compte dont le jeton a été refusé.
  Future<void> _expire(ImageHostAccount account) async {
    try {
      await _accountRepository.save(account.copyWith(expiresAt: DateTime.now()));
    } catch (error, stackTrace) {
      AppLogger.error('UploadImageUsecase', error, stackTrace);
    }
  }

  /// Retourne la photo prête à partir, ou `null` si ce n'est pas une photo.
  ///
  /// Un GIF part tel quel : le réencoder lui ferait perdre son animation, et le format ne porte pas de position GPS.
  /// Un PNG reste un PNG pour garder sa transparence. Tout le reste (JPEG, WebP, HEIC des iPhone) devient un JPEG. Le
  /// format de la photo rendue est vérifié sur ses octets, jamais supposé.
  ///
  /// - [picked] : contenu de la photo choisie, métadonnées comprises.
  Future<({Uint8List bytes, MediaFileFormat format})?> _prepare(Uint8List picked) async {
    final source = MediaFileFormat.detect(picked);
    if (source != null && source.isVideo) {
      return null;
    }
    if (source == MediaFileFormat.gif) {
      return (bytes: picked, format: MediaFileFormat.gif);
    }
    final output = source == MediaFileFormat.png ? MediaFileFormat.png : MediaFileFormat.jpeg;
    final sanitized = await _imageSanitizerGateway.sanitize(picked, output);
    if (MediaFileFormat.detect(sanitized) != output) {
      return null;
    }
    return (bytes: sanitized, format: output);
  }

  /// Garde la trace de l'envoi [hosted], seule à permettre de supprimer la photo plus tard.
  ///
  /// Si la trace ne peut pas être gardée, la photo est aussitôt retirée de chez l'hébergeur : en ligne sans trace,
  /// plus rien ne permettrait de la supprimer. Si ce retrait échoue aussi, elle y reste, et l'erreur est journalisée.
  ///
  /// - [gateway] : hébergeur qui a reçu la photo.
  /// - [account] : compte qui a envoyé la photo.
  /// - [hosted] : photo déposée chez l'hébergeur.
  Future<Either<UploadImageFailure, UploadedImage>> _keep(
    ImageHostGateway gateway,
    ImageHostAccount account,
    HostedImage hosted,
  ) async {
    final now = DateTime.now();
    final image = UploadedImage(
      id: UuidX.generate(),
      createdAt: now,
      updatedAt: now,
      kind: gateway.kind,
      url: hosted.url,
      deleteHandle: hosted.deleteHandle,
    );
    try {
      await _uploadedImageRepository.save(image);
      return Right(image);
    } catch (_) {
      try {
        await gateway.delete(account, hosted.deleteHandle);
      } on ImageHostException catch (deleteError, stackTrace) {
        AppLogger.error('UploadImageUsecase', deleteError, stackTrace);
      }
      rethrow;
    }
  }
}
