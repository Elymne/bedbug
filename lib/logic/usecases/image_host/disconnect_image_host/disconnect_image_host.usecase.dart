import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/usecase.dart';
import 'package:bedbug/core/logger/app_logger.dart';
import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.drift.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.failure.dart';
import 'package:bedbug/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.params.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [DisconnectImageHostUsecase].
final disconnectImageHostUsecaseProvider = Provider<DisconnectImageHostUsecase>((ref) {
  return DisconnectImageHostUsecase(ref.read(imageHostAccountRepositoryProvider), ref.read(errorLogRepositoryProvider));
});

/// Oublie le compte de l'utilisateur chez un hébergeur d'images, et ses jetons.
///
/// L'utilisateur doit pouvoir retirer à tout moment l'accès qu'il a donné à l'app. L'hébergeur demande un jeton pour
/// supprimer une image : les envois restent donc gardés, et les images des posts supprimés après la déconnexion ne
/// partent de chez l'hébergeur qu'une fois l'utilisateur reconnecté. Retirer l'autorisation côté hébergeur se fait
/// depuis la page du compte, que l'app propose à côté.
class DisconnectImageHostUsecase extends Usecase<DisconnectImageHostParams, DisconnectImageHostFailure, void> {
  /// Crée un [DisconnectImageHostUsecase].
  DisconnectImageHostUsecase(this._accountRepository, this._errorLogRepository);

  /// Repository des comptes d'hébergeur, gardés chiffrés.
  final ImageHostAccountRepository _accountRepository;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// Oublie le compte : sans effet si l'utilisateur n'était pas connecté à cet hébergeur.
  @override
  Future<Either<DisconnectImageHostFailure, void>> call(DisconnectImageHostParams params) async {
    try {
      await _accountRepository.delete(params.kind);
      return const Right(null);
    } on DataException catch (error, stackTrace) {
      AppLogger.error('DisconnectImageHostUsecase', error, stackTrace);
      return const Left(DisconnectImageHostFailure.storageError);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('DisconnectImageHostUsecase', error, stackTrace);
      return const Left(DisconnectImageHostFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('DisconnectImageHostUsecase', error, stackTrace);
      await _errorLogRepository.record(source: 'DisconnectImageHostUsecase', error: error, stackTrace: stackTrace);
      return const Left(DisconnectImageHostFailure.unknown);
    }
  }
}
