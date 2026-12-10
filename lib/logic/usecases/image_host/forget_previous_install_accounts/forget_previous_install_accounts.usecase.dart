import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/core/domain/usecase.dart';
import 'package:bedbug/core/logger/app_logger.dart';
import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.drift.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/settings/install_marker/install_marker.repository.dart';
import 'package:bedbug/infra/resources/settings/install_marker/install_marker.repository.shared_preferences.dart';
import 'package:bedbug/logic/usecases/image_host/forget_previous_install_accounts/forget_previous_install_accounts.failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [ForgetPreviousInstallAccountsUsecase].
final forgetPreviousInstallAccountsUsecaseProvider = Provider<ForgetPreviousInstallAccountsUsecase>((ref) {
  return ForgetPreviousInstallAccountsUsecase(
    ref.read(imageHostAccountRepositoryProvider),
    ref.read(installMarkerRepositoryProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

/// Oublie, au premier lancement d'une installation, les comptes d'hébergeur laissés par une installation précédente.
///
/// Sur iOS, le Keychain survit à la désinstallation de l'app : sans ce nettoyage, une réinstallation retrouverait le
/// compte Dropbox associé alors que tous les contenus ont disparu. Android efface déjà tout à la désinstallation : l'app
/// se comporte ainsi de la même façon sur les deux systèmes. Lancé à chaque démarrage, il ne fait rien une fois la
/// marque d'installation posée.
class ForgetPreviousInstallAccountsUsecase extends Usecase<NoParams, ForgetPreviousInstallAccountsFailure, void> {
  /// Crée un [ForgetPreviousInstallAccountsUsecase].
  ForgetPreviousInstallAccountsUsecase(
    this._accountRepository,
    this._installMarkerRepository,
    this._errorLogRepository,
  );

  /// Repository des comptes d'hébergeur, gardés chiffrés.
  final ImageHostAccountRepository _accountRepository;

  /// Repository de la marque d'installation.
  final InstallMarkerRepository _installMarkerRepository;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// Oublie les comptes puis pose la marque, dans cet ordre : si l'oubli échoue, la marque reste absente et le
  /// nettoyage est retenté au démarrage suivant.
  @override
  Future<Either<ForgetPreviousInstallAccountsFailure, void>> call(NoParams params) async {
    try {
      if (await _installMarkerRepository.isMarked()) {
        return const Right(null);
      }
      await _accountRepository.deleteAll();
      await _installMarkerRepository.mark();
      return const Right(null);
    } on DataException catch (error, stackTrace) {
      AppLogger.error('ForgetPreviousInstallAccountsUsecase', error, stackTrace);
      return const Left(ForgetPreviousInstallAccountsFailure.invalidData);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('ForgetPreviousInstallAccountsUsecase', error, stackTrace);
      return const Left(ForgetPreviousInstallAccountsFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('ForgetPreviousInstallAccountsUsecase', error, stackTrace);
      await _errorLogRepository.record(
        source: 'ForgetPreviousInstallAccountsUsecase',
        error: error,
        stackTrace: stackTrace,
      );
      return const Left(ForgetPreviousInstallAccountsFailure.unknown);
    }
  }
}
