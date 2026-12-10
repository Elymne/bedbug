import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SecureStorageImageHostAccountRepository repository;

  final account = ImageHostAccount(
    kind: ImageHostKind.dropbox,
    accountId: '42',
    username: 'bedbug',
    accessToken: 'secret-token',
    accessTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800000),
    refreshToken: 'refresh-token',
    expiresAt: DateTime.fromMillisecondsSinceEpoch(1800000000000),
  );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    repository = SecureStorageImageHostAccountRepository(const FlutterSecureStorage());
  });

  test('ne retourne aucun compte tant que rien n\'est associé', () async {
    expect(await repository.get(ImageHostKind.dropbox), isNull);
    expect(await repository.getAll(), isEmpty);
  });

  test('relit le compte enregistré, jeton et expiration compris', () async {
    await repository.save(account);

    expect(await repository.get(ImageHostKind.dropbox), account);
    expect(await repository.getAll(), [account]);
  });

  test('remplace le compte précédent du même hébergeur', () async {
    await repository.save(account);
    final reconnected = ImageHostAccount(
      kind: ImageHostKind.dropbox,
      accountId: '42',
      username: 'bedbug',
      accessToken: 'new-token',
      accessTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800000),
      refreshToken: 'refresh-token',
      expiresAt: DateTime.fromMillisecondsSinceEpoch(1900000000000),
    );
    await repository.save(reconnected);

    expect(await repository.getAll(), [reconnected]);
  });

  test('oublie le compte supprimé', () async {
    await repository.save(account);
    await repository.delete(ImageHostKind.dropbox);

    expect(await repository.get(ImageHostKind.dropbox), isNull);
  });

  test('lève une DataException sur une valeur corrompue', () async {
    FlutterSecureStorage.setMockInitialValues({'image_host_account.1': 'pas du json'});

    expect(repository.get(ImageHostKind.dropbox), throwsA(isA<DataException>()));
  });

  test('ne révèle pas le jeton dans toString', () {
    expect(account.toString(), isNot(contains('secret-token')));
  });
}
