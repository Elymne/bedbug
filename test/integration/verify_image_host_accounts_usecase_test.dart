import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/verify_image_host_accounts/verify_image_host_accounts.usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/drift_test_helper.dart';
import '../helpers/fake_image_host_gateway.dart';

/// Vérification des comptes auprès de leur hébergeur : seul un refus explicite du jeton marque un compte expiré.
void main() {
  late ProviderContainer container;
  late FakeImageHostGateway imgur;

  /// Compte Imgur dont le jeton expire dans [validFor].
  ///
  /// - [validFor] : temps restant avant l'expiration, négatif pour un jeton déjà expiré.
  ImageHostAccount account({Duration validFor = const Duration(days: 10)}) {
    return ImageHostAccount(
      kind: ImageHostKind.imgur,
      accountId: '42',
      username: 'bedbug',
      accessToken: 'secret-token',
      expiresAt: DateTime.fromMillisecondsSinceEpoch(DateTime.now().add(validFor).millisecondsSinceEpoch),
    );
  }

  /// Lance la vérification et retourne le nombre de comptes marqués expirés.
  Future<int> verify() async {
    final result = await container.read(verifyImageHostAccountsUsecaseProvider)(const NoParams());
    return result.right!;
  }

  /// Retourne le compte Imgur gardé sur l'appareil.
  Future<ImageHostAccount?> storedAccount() {
    return container.read(imageHostAccountRepositoryProvider).get(ImageHostKind.imgur);
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    imgur = FakeImageHostGateway();
    container = createTestContainer(
      overrides: [
        imageHostRegistryProvider.overrideWithValue(ImageHostRegistry([imgur])),
      ],
    );
  });

  tearDown(() {
    container.dispose();
  });

  test('un jeton accepté laisse le compte tel quel', () async {
    final saved = account();
    await container.read(imageHostAccountRepositoryProvider).save(saved);

    expect(await verify(), 0);
    expect(await storedAccount(), saved);
    expect(imgur.verifyCalls, hasLength(1));
  });

  test('un jeton refusé avant sa date marque le compte expiré, en gardant son pseudo', () async {
    await container.read(imageHostAccountRepositoryProvider).save(account());
    imgur.verifyError = ImageHostErrorReason.unauthorized;

    expect(await verify(), 1);
    final stored = await storedAccount();
    expect(stored!.username, 'bedbug');
    expect(ImageHostAccount.isExpired(stored.expiresAt, DateTime.now()), isTrue);
  });

  for (final reason in [ImageHostErrorReason.network, ImageHostErrorReason.rateLimited, ImageHostErrorReason.unknown]) {
    test('une panne (${reason.name}) ne déconnecte pas l\'utilisateur', () async {
      final saved = account();
      await container.read(imageHostAccountRepositoryProvider).save(saved);
      imgur.verifyError = reason;

      expect(await verify(), 0);
      expect(await storedAccount(), saved);
    });
  }

  test('un compte déjà expiré n\'est pas vérifié : pas d\'appel au quota pour rien', () async {
    await container.read(imageHostAccountRepositoryProvider).save(account(validFor: const Duration(days: -1)));

    expect(await verify(), 0);
    expect(imgur.verifyCalls, isEmpty);
  });

  test('sans compte, ou dans un build sans identifiant Imgur, rien n\'est vérifié', () async {
    expect(await verify(), 0);

    await container.read(imageHostAccountRepositoryProvider).save(account());
    imgur.isAvailableInBuild = false;
    expect(await verify(), 0);
    expect(imgur.verifyCalls, isEmpty);
  });
}
