import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.mapper.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/settings/install_marker/install_marker.repository.shared_preferences.dart';
import 'package:bedbug/logic/usecases/image_host/forget_previous_install_accounts/forget_previous_install_accounts.usecase.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_error_log_repository.dart';

void main() {
  final account = ImageHostAccount(
    kind: ImageHostKind.dropbox,
    accountId: '42',
    username: 'bedbug',
    accessToken: 'secret-token',
    accessTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800000),
    refreshToken: 'refresh-token',
    expiresAt: DateTime.fromMillisecondsSinceEpoch(1800000000000),
  );

  late SecureStorageImageHostAccountRepository accountRepository;
  late SharedPreferencesInstallMarkerRepository installMarkerRepository;
  late ForgetPreviousInstallAccountsUsecase usecase;

  /// Prépare un téléphone dont le stockage chiffré garde déjà [account], et dont les préférences valent [preferences].
  ///
  /// - [preferences] : préférences de l'installation en cours.
  void arrange(Map<String, Object> preferences) {
    FlutterSecureStorage.setMockInitialValues({
      'image_host_account.1': ImageHostAccountSecureStorageMapper.toValue(account),
    });
    SharedPreferences.setMockInitialValues(preferences);
    accountRepository = SecureStorageImageHostAccountRepository(const FlutterSecureStorage());
    installMarkerRepository = SharedPreferencesInstallMarkerRepository();
    usecase = ForgetPreviousInstallAccountsUsecase(
      accountRepository,
      installMarkerRepository,
      FakeErrorLogRepository(),
    );
  }

  test('oublie le compte laissé par une installation précédente, puis pose la marque', () async {
    arrange({});

    final result = await usecase(const NoParams());

    expect(result.isSuccess, isTrue);
    expect(await accountRepository.getAll(), isEmpty);
    expect(await installMarkerRepository.isMarked(), isTrue);
  });

  test('garde le compte associé sur cette installation', () async {
    arrange({'install_marker': true});

    final result = await usecase(const NoParams());

    expect(result.isSuccess, isTrue);
    expect(await accountRepository.getAll(), [account]);
  });
}
