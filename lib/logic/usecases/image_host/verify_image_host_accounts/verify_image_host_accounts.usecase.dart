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
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.failure.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.params.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.service.dart';
import 'package:bedbug/logic/usecases/image_host/verify_image_host_accounts/verify_image_host_accounts.failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [VerifyImageHostAccountsUsecase].
final verifyImageHostAccountsUsecaseProvider = Provider<VerifyImageHostAccountsUsecase>((ref) {
  return VerifyImageHostAccountsUsecase(
    ref.read(imageHostRegistryProvider),
    ref.read(imageHostAccountRepositoryProvider),
    ref.read(getUsableImageHostAccountServiceProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

/// Demande à chaque hébergeur s'il accepte encore les jetons du compte associé, et marque expirés ceux qu'il refuse.
///
/// La date d'expiration gardée sur l'appareil ne suffit pas : l'utilisateur peut retirer l'accès de l'app depuis son
/// compte, et les jetons sont alors refusés bien avant cette date. Sans cette vérification, les réglages afficheraient
/// un compte connecté qui ne peut plus rien envoyer, sans proposer de se reconnecter. Seul un refus explicite marque le
/// compte expiré : l'app sert souvent sans internet, et une panne ne doit jamais déconnecter l'utilisateur.
///
/// Elle n'est lancée qu'à l'ouverture de la page des hébergeurs, et seulement pour les comptes encore valides d'après
/// leur date : inutile de solliciter l'hébergeur plus souvent.
///
/// Retourne le nombre de comptes marqués expirés.
class VerifyImageHostAccountsUsecase extends Usecase<NoParams, VerifyImageHostAccountsFailure, int> {
  /// Crée un [VerifyImageHostAccountsUsecase].
  VerifyImageHostAccountsUsecase(
    this._registry,
    this._accountRepository,
    this._getUsableAccountService,
    this._errorLogRepository,
  );

  /// Hébergeurs connus de l'app.
  final ImageHostRegistry _registry;

  /// Repository des comptes d'hébergeur, gardés chiffrés.
  final ImageHostAccountRepository _accountRepository;

  /// Compte de l'utilisateur, avec un jeton d'accès renouvelé si besoin. Un renouvellement refusé marque déjà le
  /// compte expiré.
  final GetUsableImageHostAccountService _getUsableAccountService;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// Vérifie les comptes un par un : un hébergeur injoignable ne bloque pas la vérification des autres.
  @override
  Future<Either<VerifyImageHostAccountsFailure, int>> call(NoParams params) async {
    try {
      var expiredCount = 0;
      final now = DateTime.now();
      for (final stored in await _accountRepository.getAll()) {
        final gateway = _registry.of(stored.kind);
        if (!gateway.isAvailable() || ImageHostAccount.isExpired(stored.expiresAt, now)) {
          continue;
        }
        final usable = await _getUsableAccountService(GetUsableImageHostAccountParams(kind: stored.kind));
        if (usable.left == GetUsableImageHostAccountFailure.reconnectionRequired) {
          expiredCount++;
        }
        final account = usable.right;
        if (account == null) {
          continue;
        }
        try {
          await gateway.verify(account);
        } on ImageHostException catch (error, stackTrace) {
          AppLogger.error('VerifyImageHostAccountsUsecase', error, stackTrace);
          if (error.reason != ImageHostErrorReason.unauthorized) {
            continue;
          }
          await _accountRepository.save(account.copyWith(expiresAt: DateTime.now()));
          expiredCount++;
        }
      }
      return Right(expiredCount);
    } on DataException catch (error, stackTrace) {
      AppLogger.error('VerifyImageHostAccountsUsecase', error, stackTrace);
      return const Left(VerifyImageHostAccountsFailure.invalidData);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('VerifyImageHostAccountsUsecase', error, stackTrace);
      return const Left(VerifyImageHostAccountsFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('VerifyImageHostAccountsUsecase', error, stackTrace);
      await _errorLogRepository.record(source: 'VerifyImageHostAccountsUsecase', error: error, stackTrace: stackTrace);
      return const Left(VerifyImageHostAccountsFailure.unknown);
    }
  }
}
