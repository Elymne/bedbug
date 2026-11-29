import 'package:bedbug/application/screens/create/create_form/create_form.notifier.dart';
import 'package:bedbug/application/screens/create/media_upload_button/media_upload_button.notifier.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.gateway.flutter_image_compress.dart';
import 'package:bedbug/infra/gateways/media/photo_picker/photo_picker.gateway.image_picker.dart';
import 'package:bedbug/infra/resources/content/content/content_type.enum.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/drift_test_helper.dart';
import '../helpers/fake_image_host_gateway.dart';
import '../helpers/fake_photo_gateways.dart';

/// Parcours d'une photo dans le formulaire de création : envoi depuis le bouton, retrait de la liste, publication.
///
/// Les notifiers de l'écran tournent sur les vrais cas d'usage ; seuls Imgur, la galerie et le nettoyage des photos
/// sont simulés.
void main() {
  late ProviderContainer container;
  late FakeImageHostGateway imgur;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    imgur = FakeImageHostGateway();
    container = createTestContainer(
      overrides: [
        imageHostRegistryProvider.overrideWithValue(ImageHostRegistry([imgur])),
        photoPickerGatewayProvider.overrideWithValue(FakePhotoPickerGateway(photo: fakeJpeg(1))),
        imageSanitizerGatewayProvider.overrideWithValue(FakeImageSanitizerGateway()),
      ],
    );
    await container
        .read(imageHostAccountRepositoryProvider)
        .save(
          ImageHostAccount(
            kind: ImageHostKind.imgur,
            accountId: '42',
            username: 'bedbug',
            accessToken: 'secret-token',
            expiresAt: DateTime.now().add(const Duration(days: 10)),
          ),
        );
    // Les deux notifiers sont `autoDispose` : l'écran les garde en vie en les observant.
    container.listen(createFormNotifierProvider, (_, _) {});
    container.listen(mediaUploadButtonNotifierProvider, (_, _) {});
    await container.read(createFormNotifierProvider.future);
    await container.read(mediaUploadButtonNotifierProvider.future);
  });

  tearDown(() {
    container.dispose();
  });

  /// Notifier du formulaire de création.
  CreateFormNotifier form() {
    return container.read(createFormNotifierProvider.notifier);
  }

  /// Envoie une photo depuis le bouton du formulaire, et retourne son adresse.
  Future<String> uploadFromButton() async {
    await container.read(mediaUploadButtonNotifierProvider.notifier).upload();
    return form().mediaUrlsControl.value!.last;
  }

  test('le bouton est proposé quand un compte Imgur est utilisable', () {
    final state = container.read(mediaUploadButtonNotifierProvider).requireValue;

    expect(state.isAnyHostAvailable, isTrue);
    expect(state.connectedKind, ImageHostKind.imgur);
  });

  test('une photo envoyée et publiée est rattachée au post, pas une adresse collée à la main', () async {
    final url = await uploadFromButton();
    form().mediaUrlInputControl.value = 'https://i.imgur.com/manual.png';
    form().addMediaUrl();
    form().typeControl.value = ContentType.media;
    form().mediaTitleControl.value = 'Ma photo';
    form().flairControl.value = 'test';

    final result = await form().publish();

    final saved = result!.right!;
    expect(form().mediaUrlsControl.value, [url, 'https://i.imgur.com/manual.png']);
    final orphans = await container
        .read(uploadedImageRepositoryProvider)
        .getOrphans(DateTime.now().add(const Duration(days: 2)));
    expect(orphans, isEmpty, reason: 'la photo publiée appartient désormais au post ${saved.id}');
  });

  test('une photo envoyée puis retirée du formulaire est supprimée chez Imgur', () async {
    await uploadFromButton();
    expect(imgur.hostedHandles, hasLength(1));

    form().removeMediaUrl(0);
    await pumpEventQueue();

    expect(form().mediaUrlsControl.value, isEmpty);
    expect(imgur.hostedHandles, isEmpty);
    expect(await container.read(uploadedImageRepositoryProvider).getOrphans(DateTime.now()), isEmpty);
  });

  test('une adresse collée à la main puis retirée ne touche pas Imgur', () async {
    form().mediaUrlInputControl.value = 'https://i.imgur.com/manual.png';
    form().addMediaUrl();

    form().removeMediaUrl(0);
    await pumpEventQueue();

    expect(imgur.deleteCalls, isEmpty);
  });

  test('une photo retirée pendant une panne d\'Imgur reste suivie, pour la purge', () async {
    await uploadFromButton();
    imgur.outage = ImageHostErrorReason.network;

    form().removeMediaUrl(0);
    await pumpEventQueue();

    expect(imgur.hostedHandles, hasLength(1));
    final orphans = await container
        .read(uploadedImageRepositoryProvider)
        .getOrphans(DateTime.now().add(const Duration(days: 2)));
    expect(orphans, hasLength(1));
  });

  test('un envoi qui échoue n\'ajoute rien et affiche un message', () async {
    imgur.uploadError = ImageHostErrorReason.network;

    await container.read(mediaUploadButtonNotifierProvider.notifier).upload();

    final state = container.read(mediaUploadButtonNotifierProvider).requireValue;
    expect(form().mediaUrlsControl.value, isEmpty);
    expect(state.failureMessage, isNotNull);
    expect(state.connectedKind, ImageHostKind.imgur);
  });

  test('un compte oublié entre-temps remplace le bouton par le lien vers les hébergeurs', () async {
    await container.read(imageHostAccountRepositoryProvider).delete(ImageHostKind.imgur);

    await container.read(mediaUploadButtonNotifierProvider.notifier).upload();

    final state = container.read(mediaUploadButtonNotifierProvider).requireValue;
    expect(state.connectedKind, isNull);
    expect(state.isAnyHostAvailable, isTrue);
    expect(imgur.uploadCalls, isEmpty);
  });

  test('un jeton refusé pendant l\'envoi marque le compte expiré et propose de se reconnecter', () async {
    imgur.uploadError = ImageHostErrorReason.unauthorized;

    await container.read(mediaUploadButtonNotifierProvider.notifier).upload();

    final state = container.read(mediaUploadButtonNotifierProvider).requireValue;
    expect(state.reconnectionKind, ImageHostKind.imgur);
    expect(state.connectedKind, isNull, reason: 'le lien vers les hébergeurs remplace le bouton');
    expect(state.failureMessage, isNull, reason: 'la popup de reconnexion explique le refus');
    final stored = await container.read(imageHostAccountRepositoryProvider).get(ImageHostKind.imgur);
    expect(ImageHostAccount.isExpired(stored!.expiresAt, DateTime.now()), isTrue);
  });

  test('se reconnecter depuis la popup fait revenir le bouton d\'envoi', () async {
    imgur.uploadError = ImageHostErrorReason.unauthorized;
    await container.read(mediaUploadButtonNotifierProvider.notifier).upload();
    imgur
      ..uploadError = null
      ..connectedAccount = ImageHostAccount(
        kind: ImageHostKind.imgur,
        accountId: '42',
        username: 'bedbug',
        accessToken: 'new-token',
        expiresAt: DateTime.now().add(const Duration(days: 30)),
      );

    await container.read(mediaUploadButtonNotifierProvider.notifier).reconnect(ImageHostKind.imgur);

    final state = container.read(mediaUploadButtonNotifierProvider).requireValue;
    expect(state.connectedKind, ImageHostKind.imgur);
    expect(state.reconnectionKind, isNull);
    expect(state.failureMessage, isNull);
  });

  test('une reconnexion abandonnée laisse le lien, sans message', () async {
    imgur.uploadError = ImageHostErrorReason.unauthorized;
    await container.read(mediaUploadButtonNotifierProvider.notifier).upload();
    imgur.connectError = ImageHostErrorReason.cancelled;

    await container.read(mediaUploadButtonNotifierProvider.notifier).reconnect(ImageHostKind.imgur);

    final state = container.read(mediaUploadButtonNotifierProvider).requireValue;
    expect(state.connectedKind, isNull);
    expect(state.reconnectionKind, isNull, reason: 'la popup ne revient pas en boucle');
    expect(state.failureMessage, isNull);
  });

  test('un build sans identifiant Imgur ne propose pas l\'envoi', () async {
    imgur.isAvailableInBuild = false;
    container.invalidate(mediaUploadButtonNotifierProvider);

    final state = await container.read(mediaUploadButtonNotifierProvider.future);

    expect(state.isAnyHostAvailable, isFalse);
  });
}
