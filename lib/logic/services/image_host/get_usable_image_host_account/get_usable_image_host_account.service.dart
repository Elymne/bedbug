import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/service.dart';
import 'package:bedbug/core/logger/app_logger.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.drift.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.failure.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.params.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Avance prise sur l'expiration du jeton d'accès : une demande longue ne doit pas être refusée en cours de route.
const Duration _accessTokenRenewalMargin = Duration(minutes: 5);

/// Provider du [GetUsableImageHostAccountService].
final getUsableImageHostAccountServiceProvider = Provider<GetUsableImageHostAccountService>((ref) {
  return GetUsableImageHostAccountService(
    ref.read(imageHostRegistryProvider),
    ref.read(imageHostAccountRepositoryProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

/// Retourne le compte de l'utilisateur chez un hébergeur, avec un jeton d'accès valable pour les minutes qui
/// viennent.
///
/// Le jeton d'accès d'un hébergeur ne vit que quelques heures : avant chaque envoi, suppression ou vérification, il
/// faut le renouveler s'il a expiré, puis garder le nouveau. Envoyer une photo, la retirer du formulaire, purger les
/// images orphelines et vérifier les comptes ont tous besoin de ce même enchaînement, écrit ici une seule fois.
///
/// Un renouvellement refusé par l'hébergeur veut dire que l'utilisateur a retiré l'accès de l'app : le compte est
/// alors marqué expiré, pour que les réglages proposent de se reconnecter. Une panne, elle, ne marque jamais le compte.
class GetUsableImageHostAccountService
    extends Service<GetUsableImageHostAccountParams, GetUsableImageHostAccountFailure, ImageHostAccount> {
  /// Crée un [GetUsableImageHostAccountService].
  GetUsableImageHostAccountService(this._registry, this._accountRepository, this._errorLogRepository);

  /// Hébergeurs connus de l'app.
  final ImageHostRegistry _registry;

  /// Repository des comptes d'hébergeur, gardés chiffrés.
  final ImageHostAccountRepository _accountRepository;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// Ne contacte l'hébergeur que si le jeton d'accès doit être renouvelé : la plupart des appels ne coûtent qu'une
  /// lecture du stockage chiffré.
  @override
  Future<Either<GetUsableImageHostAccountFailure, ImageHostAccount>> call(
    GetUsableImageHostAccountParams params,
  ) async {
    try {
      final gateway = _registry.of(params.kind);
      if (!gateway.isAvailable()) {
        return const Left(GetUsableImageHostAccountFailure.unavailable);
      }
      final account = await _accountRepository.get(params.kind);
      if (account == null) {
        return const Left(GetUsableImageHostAccountFailure.notConnected);
      }
      final now = DateTime.now();
      if (ImageHostAccount.isExpired(account.expiresAt, now)) {
        return const Left(GetUsableImageHostAccountFailure.reconnectionRequired);
      }
      if (!ImageHostAccount.isAccessTokenStale(account.accessTokenExpiresAt, now, _accessTokenRenewalMargin)) {
        return Right(account);
      }

      final ImageHostAccount refreshed;
      try {
        refreshed = await gateway.refresh(account);
      } on ImageHostException catch (error, stackTrace) {
        AppLogger.error('GetUsableImageHostAccountService', error, stackTrace);
        if (error.reason == ImageHostErrorReason.unauthorized) {
          await _accountRepository.save(account.copyWith(expiresAt: DateTime.now()));
        }
        return Left(switch (error.reason) {
          ImageHostErrorReason.unauthorized => GetUsableImageHostAccountFailure.reconnectionRequired,
          ImageHostErrorReason.network => GetUsableImageHostAccountFailure.network,
          ImageHostErrorReason.rateLimited => GetUsableImageHostAccountFailure.rateLimited,
          ImageHostErrorReason.rejected => GetUsableImageHostAccountFailure.hostError,
          ImageHostErrorReason.cancelled => GetUsableImageHostAccountFailure.hostError,
          ImageHostErrorReason.unknown => GetUsableImageHostAccountFailure.hostError,
        });
      }
      await _accountRepository.save(refreshed);
      return Right(refreshed);
    } on DataException catch (error, stackTrace) {
      AppLogger.error('GetUsableImageHostAccountService', error, stackTrace);
      return const Left(GetUsableImageHostAccountFailure.invalidData);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('GetUsableImageHostAccountService', error, stackTrace);
      return const Left(GetUsableImageHostAccountFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('GetUsableImageHostAccountService', error, stackTrace);
      await _errorLogRepository.record(
        source: 'GetUsableImageHostAccountService',
        error: error,
        stackTrace: stackTrace,
      );
      return const Left(GetUsableImageHostAccountFailure.unknown);
    }
  }
}
