import 'package:bedbug/core/domain/either.dart';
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
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.failure.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.params.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [ConnectImageHostUsecase].
final connectImageHostUsecaseProvider = Provider<ConnectImageHostUsecase>((ref) {
  return ConnectImageHostUsecase(
    ref.read(imageHostRegistryProvider),
    ref.read(imageHostAccountRepositoryProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

/// Connecte l'utilisateur à son propre compte chez un hébergeur d'images, et garde ce compte chiffré sur l'appareil.
///
/// L'app n'envoie aucune image depuis un compte à elle : chaque image part du compte de son auteur, qui en répond
/// devant l'hébergeur. Cette connexion est donc obligatoire avant le premier envoi, et à refaire quand le jeton a
/// expiré. Elle sert aussi de création de compte : la page de l'hébergeur propose l'inscription. Une nouvelle
/// connexion remplace le compte précédent du même hébergeur.
class ConnectImageHostUsecase extends Usecase<ConnectImageHostParams, ConnectImageHostFailure, ImageHostAccount> {
  /// Crée un [ConnectImageHostUsecase].
  ConnectImageHostUsecase(this._registry, this._accountRepository, this._errorLogRepository);

  /// Hébergeurs connus de l'app.
  final ImageHostRegistry _registry;

  /// Repository des comptes d'hébergeur, gardés chiffrés.
  final ImageHostAccountRepository _accountRepository;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// Vérifie que l'hébergeur est utilisable avant d'ouvrir sa page : sans identifiant d'app, la page refuserait la
  /// connexion après que l'utilisateur a saisi son mot de passe.
  @override
  Future<Either<ConnectImageHostFailure, ImageHostAccount>> call(ConnectImageHostParams params) async {
    try {
      final gateway = _registry.of(params.kind);
      if (!gateway.isAvailable()) {
        return const Left(ConnectImageHostFailure.unavailable);
      }
      final account = await gateway.connect();
      await _accountRepository.save(account);
      return Right(account);
    } on ImageHostException catch (error, stackTrace) {
      // Fermer la page n'est pas une erreur : rien à journaliser.
      if (error.reason != ImageHostErrorReason.cancelled) {
        AppLogger.error('ConnectImageHostUsecase', error, stackTrace);
      }
      return Left(switch (error.reason) {
        ImageHostErrorReason.cancelled => ConnectImageHostFailure.cancelled,
        ImageHostErrorReason.network => ConnectImageHostFailure.network,
        ImageHostErrorReason.rateLimited => ConnectImageHostFailure.rateLimited,
        ImageHostErrorReason.unauthorized => ConnectImageHostFailure.hostError,
        ImageHostErrorReason.rejected => ConnectImageHostFailure.hostError,
        ImageHostErrorReason.unknown => ConnectImageHostFailure.hostError,
      });
    } on DataException catch (error, stackTrace) {
      AppLogger.error('ConnectImageHostUsecase', error, stackTrace);
      return const Left(ConnectImageHostFailure.storageError);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('ConnectImageHostUsecase', error, stackTrace);
      return const Left(ConnectImageHostFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('ConnectImageHostUsecase', error, stackTrace);
      await _errorLogRepository.record(source: 'ConnectImageHostUsecase', error: error, stackTrace: stackTrace);
      return const Left(ConnectImageHostFailure.unknown);
    }
  }
}
