import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/resources/drift.database.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.drift.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/drift_test_helper.dart';
import '../helpers/fake_error_log_repository.dart';
import '../helpers/fake_image_host_gateway.dart';

/// Crée un envoi jamais publié, fait il y a [age].
///
/// - [id] : identifiant de l'envoi, repris dans son code de suppression.
/// - [age] : ancienneté de l'envoi.
UploadedImage _unpublished(String id, Duration age) {
  final uploadedAt = DateTime.now().subtract(age);
  return UploadedImage(
    id: id,
    createdAt: uploadedAt,
    updatedAt: uploadedAt,
    kind: ImageHostKind.imgur,
    url: 'https://i.imgur.com/$id.png',
    deleteHandle: 'delete-$id',
  );
}

void main() {
  late ProviderContainer container;
  late DriftUploadedImageRepository repository;

  setUp(() {
    container = createTestContainer();
    repository = DriftUploadedImageRepository(container.read(appDatabaseProvider));
  });

  tearDown(() {
    container.dispose();
  });

  /// Crée le use case sur un registre réduit à [gateway].
  ///
  /// - [gateway] : faux hébergeur Imgur.
  PurgeOrphanHostedImagesUsecase build(FakeImageHostGateway gateway) {
    return PurgeOrphanHostedImagesUsecase(ImageHostRegistry([gateway]), repository, FakeErrorLogRepository());
  }

  test('supprime chez l\'hébergeur les images abandonnées, puis oublie leur envoi', () async {
    await repository.save(_unpublished('abandoned', const Duration(hours: 25)));
    await repository.save(_unpublished('recent', const Duration(hours: 1)));
    final gateway = FakeImageHostGateway();

    final result = await build(gateway)(const NoParams());

    expect(result.right, 1);
    expect(gateway.deleteCalls, ['delete-abandoned']);
    expect(await repository.getById('abandoned'), isNull);
    expect(await repository.getById('recent'), isNotNull);
  });

  test('garde l\'envoi dont la suppression a échoué, pour réessayer au prochain démarrage', () async {
    await repository.save(_unpublished('refused', const Duration(hours: 25)));
    await repository.save(_unpublished('deleted', const Duration(hours: 26)));
    final gateway = FakeImageHostGateway(deleteErrors: {'delete-refused': ImageHostErrorReason.unknown});

    final result = await build(gateway)(const NoParams());

    expect(result.right, 1);
    expect(await repository.getById('refused'), isNotNull);
    expect(await repository.getById('deleted'), isNull);
  });

  test('laisse de côté un hébergeur injoignable, sans essayer ses autres images', () async {
    await repository.save(_unpublished('first', const Duration(hours: 25)));
    await repository.save(_unpublished('second', const Duration(hours: 26)));
    final gateway = FakeImageHostGateway(
      deleteErrors: {'delete-first': ImageHostErrorReason.network, 'delete-second': ImageHostErrorReason.network},
    );

    final result = await build(gateway)(const NoParams());

    expect(result.right, 0);
    expect(gateway.deleteCalls, hasLength(1));
    expect(await repository.getById('first'), isNotNull);
    expect(await repository.getById('second'), isNotNull);
  });
}
