import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/core/domain/usecase.dart';
import 'package:bedbug/core/logger/app_logger.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.dart';
import 'package:bedbug/infra/resources/error_log/error_log/error_log.repository.drift.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.failure.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.result.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [GetImageHostsUsecase].
final getImageHostsUsecaseProvider = Provider<GetImageHostsUsecase>((ref) {
  return GetImageHostsUsecase(
    ref.read(imageHostRegistryProvider),
    ref.read(imageHostAccountRepositoryProvider),
    ref.read(errorLogRepositoryProvider),
  );
});

/// Retourne chaque hébergeur d'images connu de l'app, avec le compte que l'utilisateur y a associé.
///
/// Les réglages présentent tous les hébergeurs, connectés ou non, pour que l'utilisateur choisisse où envoyer ses
/// images, crée son compte s'il n'en a pas, retrouve ses images sur la page de son compte, ou se reconnecte quand son
/// jeton a expiré. L'écran de création s'en sert aussi pour savoir si un hébergeur est prêt à recevoir une image.
class GetImageHostsUsecase extends Usecase<NoParams, GetImageHostsFailure, List<ImageHostOverview>> {
  /// Crée un [GetImageHostsUsecase].
  GetImageHostsUsecase(this._registry, this._accountRepository, this._errorLogRepository);

  /// Hébergeurs connus de l'app.
  final ImageHostRegistry _registry;

  /// Repository des comptes d'hébergeur, gardés chiffrés.
  final ImageHostAccountRepository _accountRepository;

  /// Journal des erreurs inattendues.
  final ErrorLogRepository _errorLogRepository;

  /// Associe à chaque hébergeur son compte, en une seule lecture du stockage chiffré.
  @override
  Future<Either<GetImageHostsFailure, List<ImageHostOverview>>> call(NoParams params) async {
    try {
      final accounts = {for (final account in await _accountRepository.getAll()) account.kind: account};
      final now = DateTime.now();
      final overviews = <ImageHostOverview>[];
      for (final gateway in _registry.all()) {
        final account = accounts[gateway.kind];
        overviews.add(
          ImageHostOverview(
            kind: gateway.kind,
            isAvailable: gateway.isAvailable(),
            signUpUrl: gateway.signUpUrl(),
            account: account,
            accountUrl: account == null ? null : gateway.accountUrl(account),
            isExpired: account != null && ImageHostAccount.isExpired(account.expiresAt, now),
          ),
        );
      }
      return Right(overviews);
    } on DataException catch (error, stackTrace) {
      AppLogger.error('GetImageHostsUsecase', error, stackTrace);
      return const Left(GetImageHostsFailure.invalidData);
    } on DatasourceException catch (error, stackTrace) {
      AppLogger.error('GetImageHostsUsecase', error, stackTrace);
      return const Left(GetImageHostsFailure.storageError);
    } catch (error, stackTrace) {
      AppLogger.error('GetImageHostsUsecase', error, stackTrace);
      await _errorLogRepository.record(source: 'GetImageHostsUsecase', error: error, stackTrace: stackTrace);
      return const Left(GetImageHostsFailure.unknown);
    }
  }
}
