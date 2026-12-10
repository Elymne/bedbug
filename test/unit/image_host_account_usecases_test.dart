import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.failure.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.params.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.params.dart';
import 'package:bedbug/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.usecase.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_error_log_repository.dart';
import '../helpers/fake_image_host_gateway.dart';

/// Crée un compte Dropbox expirant à [expiresAt].
///
/// - [expiresAt] : date d'expiration du jeton.
ImageHostAccount _account(DateTime expiresAt) {
  return ImageHostAccount(
    kind: ImageHostKind.dropbox,
    accountId: '42',
    username: 'bedbug',
    accessToken: 'secret-token',
    accessTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800000),
    refreshToken: 'refresh-token',
    expiresAt: expiresAt,
  );
}

void main() {
  // À la milliseconde près : le stockage chiffré garde les dates en millisecondes.
  final validAccount = _account(
    DateTime.fromMillisecondsSinceEpoch(DateTime.now().add(const Duration(days: 10)).millisecondsSinceEpoch),
  );
  late SecureStorageImageHostAccountRepository accountRepository;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    accountRepository = SecureStorageImageHostAccountRepository(const FlutterSecureStorage());
  });

  group('ConnectImageHostUsecase', () {
    /// Crée le use case sur un registre réduit à [gateway].
    ///
    /// - [gateway] : faux hébergeur Dropbox.
    ConnectImageHostUsecase build(FakeImageHostGateway gateway) {
      return ConnectImageHostUsecase(ImageHostRegistry([gateway]), accountRepository, FakeErrorLogRepository());
    }

    test('garde le compte auquel l\'utilisateur s\'est connecté', () async {
      final result = await build(FakeImageHostGateway(connectedAccount: validAccount))(
        const ConnectImageHostParams(kind: ImageHostKind.dropbox),
      );

      expect(result.right, validAccount);
      expect(await accountRepository.get(ImageHostKind.dropbox), validAccount);
    });

    test('n\'ouvre pas la page d\'un hébergeur indisponible dans ce build', () async {
      final result = await build(FakeImageHostGateway(isAvailableInBuild: false, connectedAccount: validAccount))(
        const ConnectImageHostParams(kind: ImageHostKind.dropbox),
      );

      expect(result.left, ConnectImageHostFailure.unavailable);
      expect(await accountRepository.getAll(), isEmpty);
    });

    test('signale une page fermée sans rien garder', () async {
      final result = await build(FakeImageHostGateway(connectError: ImageHostErrorReason.cancelled))(
        const ConnectImageHostParams(kind: ImageHostKind.dropbox),
      );

      expect(result.left, ConnectImageHostFailure.cancelled);
      expect(await accountRepository.getAll(), isEmpty);
    });
  });

  group('GetImageHostsUsecase', () {
    test('présente l\'hébergeur sans compte, avec sa page d\'inscription', () async {
      final usecase = GetImageHostsUsecase(
        ImageHostRegistry([FakeImageHostGateway()]),
        accountRepository,
        FakeErrorLogRepository(),
      );

      final hosts = (await usecase(const NoParams())).right!;

      expect(hosts.single.account, isNull);
      expect(hosts.single.accountUrl, isNull);
      expect(hosts.single.signUpUrl, Uri.parse('https://www.dropbox.com/register'));
    });

    test('présente le compte associé, et signale qu\'il faut se reconnecter une fois expiré', () async {
      await accountRepository.save(_account(DateTime.now().subtract(const Duration(minutes: 1))));
      final usecase = GetImageHostsUsecase(
        ImageHostRegistry([FakeImageHostGateway()]),
        accountRepository,
        FakeErrorLogRepository(),
      );

      final host = (await usecase(const NoParams())).right!.single;

      expect(host.account?.username, 'bedbug');
      expect(host.accountUrl, Uri.parse('https://www.dropbox.com/home'));
      expect(host.isExpired, isTrue);
    });
  });

  test('DisconnectImageHostUsecase oublie le compte et son jeton', () async {
    await accountRepository.save(validAccount);

    final result = await DisconnectImageHostUsecase(accountRepository, FakeErrorLogRepository())(
      const DisconnectImageHostParams(kind: ImageHostKind.dropbox),
    );

    expect(result.isSuccess, isTrue);
    expect(await accountRepository.get(ImageHostKind.dropbox), isNull);
  });
}
