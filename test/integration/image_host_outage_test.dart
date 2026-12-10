import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.gateway.flutter_image_compress.dart';
import 'package:bedbug/infra/gateways/media/photo_picker/photo_picker.gateway.image_picker.dart';
import 'package:bedbug/infra/resources/content/content/content_origin.enum.dart';
import 'package:bedbug/infra/resources/content/content/media_content.entity.dart';
import 'package:bedbug/infra/resources/drift.database.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.drift.dart';
import 'package:bedbug/logic/usecases/content/delete_own_content/delete_own_content.params.dart';
import 'package:bedbug/logic/usecases/content/delete_own_content/delete_own_content.usecase.dart';
import 'package:bedbug/logic/usecases/content/save_content/save_content.params.dart';
import 'package:bedbug/logic/usecases/content/save_content/save_content.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/remove_uploaded_image/remove_uploaded_image.params.dart';
import 'package:bedbug/logic/usecases/image_host/remove_uploaded_image/remove_uploaded_image.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.failure.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.params.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/drift_test_helper.dart';
import '../helpers/fake_image_host_gateway.dart';
import '../helpers/fake_photo_gateways.dart';

/// Parcours complets d'une photo (envoi, publication, suppression, purge) quand Dropbox est indisponible pendant un
/// moment : panne réseau sur plusieurs démarrages, quota dépassé, build sans identifiant Dropbox.
///
/// Chaque appel de la purge représente un démarrage de l'app. La règle vérifiée partout : une photo qui ne sert plus
/// finit toujours supprimée chez Dropbox, et son envoi n'est oublié qu'après.
void main() {
  late ProviderContainer container;
  late FakeImageHostGateway dropbox;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    dropbox = FakeImageHostGateway();
    container = createTestContainer(
      overrides: [
        imageHostRegistryProvider.overrideWithValue(ImageHostRegistry([dropbox])),
        photoPickerGatewayProvider.overrideWithValue(FakePhotoPickerGateway(photo: fakeJpeg(1))),
        imageSanitizerGatewayProvider.overrideWithValue(FakeImageSanitizerGateway()),
      ],
    );
    await container
        .read(imageHostAccountRepositoryProvider)
        .save(
          ImageHostAccount(
            kind: ImageHostKind.dropbox,
            accountId: '42',
            username: 'bedbug',
            accessToken: 'secret-token',
            accessTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800000),
            refreshToken: 'refresh-token',
            expiresAt: DateTime.now().add(const Duration(days: 10)),
          ),
        );
  });

  tearDown(() {
    container.dispose();
  });

  /// Envoie une photo chez Dropbox, comme depuis le formulaire, et retourne l'envoi.
  Future<UploadedImage> upload() async {
    final result = await container.read(uploadImageUsecaseProvider)(
      const UploadImageParams(kind: ImageHostKind.dropbox),
    );
    return result.right!;
  }

  /// Publie un contenu avec la photo [image], puis retourne son identifiant.
  ///
  /// - [id] : identifiant du contenu.
  /// - [image] : envoi publié avec le contenu.
  Future<String> publish(String id, UploadedImage image) async {
    final content = MediaContent(
      id: id,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      signatureId: 'local',
      origin: ContentOrigin.owned,
      broadcastScore: 1,
      survivalScore: 1,
      displayScore: 1,
      bounce: 0,
      sizeInBytes: 0,
      flair: 'test',
      media: [ContentMedia.fromUrl(image.url)],
      title: 'Titre $id',
    );
    final result = await container.read(saveContentUsecaseProvider)(
      SaveContentParams(content: content, uploadedImageIds: [image.id]),
    );
    expect(result.isSuccess, isTrue);
    return id;
  }

  /// Publie un contenu avec une photo, puis le supprime : sa photo doit partir de chez Dropbox.
  ///
  /// - [id] : identifiant du contenu.
  Future<UploadedImage> publishThenDelete(String id) async {
    final image = await upload();
    await publish(id, image);
    final result = await container.read(deleteOwnContentUsecaseProvider)(DeleteOwnContentParams(contentId: id));
    expect(result.isSuccess, isTrue);
    return image;
  }

  /// Lance la purge, comme à un démarrage de l'app, et retourne le nombre de photos supprimées.
  Future<int> startApp() async {
    final result = await container.read(purgeOrphanHostedImagesUsecaseProvider)(const NoParams());
    return result.right!;
  }

  /// Indique si l'app garde encore l'envoi [image], c'est-à-dire de quoi supprimer sa photo.
  ///
  /// - [image] : envoi recherché.
  Future<bool> isTracked(UploadedImage image) async {
    return await container.read(uploadedImageRepositoryProvider).getById(image.id) != null;
  }

  /// Vieillit l'envoi [image] de [age], pour simuler le temps passé depuis l'envoi.
  ///
  /// - [image] : envoi à vieillir.
  /// - [age] : temps écoulé depuis l'envoi.
  Future<void> age(UploadedImage image, Duration age) async {
    await container.read(appDatabaseProvider).customStatement(
      'UPDATE uploaded_images SET created_at = ? WHERE id = ?',
      [DateTime.now().subtract(age).millisecondsSinceEpoch, image.id],
    );
  }

  test('un post supprimé pendant une panne de plusieurs jours perd sa photo au retour d\'Dropbox', () async {
    final image = await publishThenDelete('post');
    dropbox.outage = ImageHostErrorReason.network;

    for (var day = 0; day < 3; day++) {
      expect(await startApp(), 0);
      expect(await isTracked(image), isTrue, reason: 'jour $day : la trace survit à la panne');
    }
    expect(dropbox.hostedHandles, [image.deleteHandle]);

    dropbox.outage = null;
    expect(await startApp(), 1);
    expect(dropbox.hostedHandles, isEmpty);
    expect(await isTracked(image), isFalse);

    final callsAfterRecovery = dropbox.deleteCalls.length;
    expect(await startApp(), 0);
    expect(dropbox.deleteCalls, hasLength(callsAfterRecovery), reason: 'une photo supprimée n\'est plus redemandée');
  });

  test('pendant la panne, un démarrage ne tente qu\'une suppression, quel que soit le nombre de photos', () async {
    final images = [
      for (final id in ['a', 'b', 'c']) await publishThenDelete(id),
    ];
    dropbox.outage = ImageHostErrorReason.network;

    await startApp();
    await startApp();

    expect(dropbox.deleteCalls, hasLength(2));
    dropbox.outage = null;
    expect(await startApp(), 3);
    expect(dropbox.hostedHandles, isEmpty);
    for (final image in images) {
      expect(await isTracked(image), isFalse);
    }
  });

  test('un quota dépassé pendant un moment repousse les suppressions sans en perdre', () async {
    final first = await publishThenDelete('a');
    final second = await publishThenDelete('b');
    dropbox.outage = ImageHostErrorReason.rateLimited;

    expect(await startApp(), 0);
    expect(await isTracked(first), isTrue);
    expect(await isTracked(second), isTrue);

    dropbox.outage = null;
    expect(await startApp(), 2);
    expect(dropbox.hostedHandles, isEmpty);
  });

  test('une panne qui commence en pleine purge laisse le reste au démarrage suivant', () async {
    final first = await publishThenDelete('a');
    final second = await publishThenDelete('b');
    final third = await publishThenDelete('c');
    // Envoyées à une heure d'écart : la purge les reprend dans cet ordre.
    await age(first, const Duration(hours: 3));
    await age(second, const Duration(hours: 2));
    await age(third, const Duration(hours: 1));
    dropbox.deleteErrors[second.deleteHandle] = ImageHostErrorReason.network;

    expect(await startApp(), 1);
    expect(await isTracked(first), isFalse);
    expect(await isTracked(second), isTrue);
    expect(await isTracked(third), isTrue);
    expect(
      dropbox.deleteCalls,
      isNot(contains(third.deleteHandle)),
      reason: 'Dropbox injoignable : inutile d\'insister',
    );

    dropbox.deleteErrors.clear();
    expect(await startApp(), 2);
    expect(dropbox.hostedHandles, isEmpty);
  });

  test('une photo qu\'Dropbox refuse de supprimer n\'empêche pas la suppression des autres', () async {
    final refused = await publishThenDelete('a');
    final deleted = await publishThenDelete('b');
    dropbox.deleteErrors[refused.deleteHandle] = ImageHostErrorReason.unknown;

    expect(await startApp(), 1);
    expect(await isTracked(refused), isTrue, reason: 'réessayée au prochain démarrage');
    expect(await isTracked(deleted), isFalse);
  });

  test('un build sans identifiant Dropbox garde les suppressions pour un build qui en a un', () async {
    final image = await publishThenDelete('post');
    dropbox.isAvailableInBuild = false;

    expect(await startApp(), 0);
    expect(dropbox.deleteCalls, isEmpty);
    expect(await isTracked(image), isTrue);

    dropbox.isAvailableInBuild = true;
    expect(await startApp(), 1);
    expect(dropbox.hostedHandles, isEmpty);
  });

  test('une photo publiée reste en ligne pendant et après la panne', () async {
    final image = await upload();
    await publish('post', image);
    await age(image, const Duration(days: 3));
    dropbox.outage = ImageHostErrorReason.network;

    expect(await startApp(), 0);
    dropbox.outage = null;
    expect(await startApp(), 0);

    expect(dropbox.deleteCalls, isEmpty);
    expect(dropbox.hostedHandles, [image.deleteHandle]);
  });

  test('une photo retirée du formulaire pendant la panne est supprimée plus tard par la purge', () async {
    final image = await upload();
    dropbox.outage = ImageHostErrorReason.network;

    final result = await container.read(removeUploadedImageUsecaseProvider)(
      RemoveUploadedImageParams(uploadedImageId: image.id),
    );
    expect(result.isSuccess, isTrue, reason: 'le retrait aboutit pour l\'utilisateur');
    expect(await isTracked(image), isTrue);

    dropbox.outage = null;
    expect(await startApp(), 0, reason: 'pas encore abandonnée : l\'utilisateur peut revenir sur son formulaire');

    await age(image, const Duration(hours: 25));
    expect(await startApp(), 1);
    expect(dropbox.hostedHandles, isEmpty);
  });

  test('une photo retirée du formulaire quand Dropbox répond est supprimée tout de suite', () async {
    final image = await upload();

    await container.read(removeUploadedImageUsecaseProvider)(RemoveUploadedImageParams(uploadedImageId: image.id));

    expect(dropbox.hostedHandles, isEmpty);
    expect(await isTracked(image), isFalse);
  });

  test('une photo envoyée pendant la panne n\'est pas gardée', () async {
    dropbox.outage = ImageHostErrorReason.network;

    final result = await container.read(uploadImageUsecaseProvider)(
      const UploadImageParams(kind: ImageHostKind.dropbox),
    );

    expect(result.left, UploadImageFailure.network);
    expect(await container.read(uploadedImageRepositoryProvider).getOrphans(DateTime.now()), isEmpty);
  });
}
