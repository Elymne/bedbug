import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.registry.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.service.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.failure.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.params.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.usecase.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_error_log_repository.dart';
import '../helpers/fake_image_host_gateway.dart';
import '../helpers/fake_photo_gateways.dart';

/// Faux repository des envois, en mémoire, qui peut refuser d'enregistrer.
class _FakeUploadedImageRepository implements UploadedImageRepository {
  /// Crée un [_FakeUploadedImageRepository].
  ///
  /// - [isSaveFailing] : `true` pour que [save] échoue comme une base pleine.
  _FakeUploadedImageRepository({this.isSaveFailing = false});

  /// `true` pour que [save] échoue comme une base pleine.
  final bool isSaveFailing;

  /// Envois enregistrés.
  final List<UploadedImage> saved = [];

  @override
  Future<void> save(UploadedImage image) async {
    if (isSaveFailing) {
      throw const DatasourceException('_FakeUploadedImageRepository', 'base pleine');
    }
    saved.add(image);
  }

  @override
  Future<UploadedImage?> getById(String id) async {
    return null;
  }

  @override
  Future<void> attachToContent(List<String> ids, String contentId, DateTime attachedAt) async {}

  @override
  Future<List<UploadedImage>> getOrphans(DateTime unpublishedBefore) async {
    return const [];
  }

  @override
  Future<void> deleteMany(List<String> ids) async {}
}

void main() {
  late SecureStorageImageHostAccountRepository accountRepository;
  late FakeImageHostGateway dropbox;
  late FakePhotoPickerGateway picker;
  late FakeImageSanitizerGateway sanitizer;
  late _FakeUploadedImageRepository uploadedImageRepository;

  /// Associe un compte Dropbox expirant dans [validity].
  ///
  /// - [validity] : temps restant avant l'expiration du compte, négatif pour un compte expiré.
  /// - [accessTokenValidity] : temps restant avant l'expiration du jeton d'accès, négatif pour un jeton à renouveler.
  Future<void> connect(Duration validity, {Duration accessTokenValidity = const Duration(hours: 4)}) async {
    await accountRepository.save(
      ImageHostAccount(
        kind: ImageHostKind.dropbox,
        accountId: '42',
        username: 'bedbug',
        accessToken: 'secret-token',
        accessTokenExpiresAt: DateTime.now().add(accessTokenValidity),
        refreshToken: 'refresh-token',
        expiresAt: DateTime.now().add(validity),
      ),
    );
  }

  /// Lance l'envoi d'une photo chez Dropbox.
  Future<({UploadImageFailure? failure, UploadedImage? image})> uploadPhoto() async {
    final registry = ImageHostRegistry([dropbox]);
    final result = await UploadImageUsecase(
      registry,
      accountRepository,
      GetUsableImageHostAccountService(registry, accountRepository, FakeErrorLogRepository()),
      picker,
      sanitizer,
      uploadedImageRepository,
      FakeErrorLogRepository(),
    )(const UploadImageParams(kind: ImageHostKind.dropbox));
    return (failure: result.left, image: result.right);
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    accountRepository = SecureStorageImageHostAccountRepository(const FlutterSecureStorage());
    dropbox = FakeImageHostGateway();
    picker = FakePhotoPickerGateway(photo: fakeJpeg(1));
    sanitizer = FakeImageSanitizerGateway();
    uploadedImageRepository = _FakeUploadedImageRepository();
  });

  test('envoie la photo nettoyée, jamais l\'originale, et garde l\'envoi sans contenu', () async {
    await connect(const Duration(days: 1));

    final upload = await uploadPhoto();

    expect(sanitizer.received, [fakeJpeg(1)]);
    expect(dropbox.uploadCalls, [fakeJpeg(0)]);
    expect(upload.image?.contentId, isNull);
    expect(uploadedImageRepository.saved, [upload.image]);
  });

  test('garde un PNG en PNG, pour sa transparence', () async {
    await connect(const Duration(days: 1));
    picker.photo = fakePng(1);

    await uploadPhoto();

    expect(dropbox.uploadCalls, [fakePng(0)]);
  });

  test('envoie un GIF tel quel, pour garder son animation', () async {
    await connect(const Duration(days: 1));
    final gif = Uint8List.fromList([...'GIF89a'.codeUnits, 1]);
    picker.photo = gif;

    await uploadPhoto();

    expect(sanitizer.received, isEmpty);
    expect(dropbox.uploadCalls, [gif]);
  });

  test('refuse une vidéo', () async {
    await connect(const Duration(days: 1));
    picker.photo = Uint8List.fromList([0x1A, 0x45, 0xDF, 0xA3, 1]);

    expect((await uploadPhoto()).failure, UploadImageFailure.unreadableImage);
    expect(dropbox.uploadCalls, isEmpty);
  });

  test('n\'ouvre pas la galerie sans compte associé', () async {
    expect((await uploadPhoto()).failure, UploadImageFailure.notConnected);
    expect(picker.pickCount, 0);
  });

  test('n\'ouvre pas la galerie avec un jeton expiré', () async {
    await connect(const Duration(minutes: -1));

    expect((await uploadPhoto()).failure, UploadImageFailure.reconnectionRequired);
    expect(picker.pickCount, 0);
  });

  test('demande de se reconnecter quand Dropbox refuse le jeton', () async {
    await connect(const Duration(days: 1));
    dropbox.uploadError = ImageHostErrorReason.unauthorized;

    expect((await uploadPhoto()).failure, UploadImageFailure.reconnectionRequired);
  });

  test('renouvelle un jeton d\'accès expiré avant l\'envoi, et garde le nouveau', () async {
    await connect(const Duration(days: 1), accessTokenValidity: const Duration(minutes: -1));

    expect((await uploadPhoto()).failure, isNull);
    expect(dropbox.refreshCalls, hasLength(1));
    expect((await accountRepository.get(ImageHostKind.dropbox))!.accessToken, 'refreshed-1');
  });

  test('demande de se reconnecter quand Dropbox refuse le renouvellement du jeton', () async {
    await connect(const Duration(days: 1), accessTokenValidity: const Duration(minutes: -1));
    dropbox.refreshError = ImageHostErrorReason.unauthorized;

    expect((await uploadPhoto()).failure, UploadImageFailure.reconnectionRequired);
    expect(picker.pickCount, 0);
    final stored = await accountRepository.get(ImageHostKind.dropbox);
    expect(ImageHostAccount.isExpired(stored!.expiresAt, DateTime.now()), isTrue);
  });

  test('une panne pendant le renouvellement ne déconnecte pas l\'utilisateur', () async {
    await connect(const Duration(days: 1), accessTokenValidity: const Duration(minutes: -1));
    dropbox.refreshError = ImageHostErrorReason.network;

    expect((await uploadPhoto()).failure, UploadImageFailure.network);
    final stored = await accountRepository.get(ImageHostKind.dropbox);
    expect(ImageHostAccount.isExpired(stored!.expiresAt, DateTime.now()), isFalse);
  });

  test('ne fait rien quand l\'utilisateur ferme la galerie', () async {
    await connect(const Duration(days: 1));
    picker.photo = null;

    expect((await uploadPhoto()).failure, UploadImageFailure.cancelled);
    expect(dropbox.uploadCalls, isEmpty);
  });

  test('retire la photo de chez Dropbox quand son envoi ne peut pas être gardé', () async {
    await connect(const Duration(days: 1));
    uploadedImageRepository = _FakeUploadedImageRepository(isSaveFailing: true);

    expect((await uploadPhoto()).failure, UploadImageFailure.storageError);
    expect(dropbox.uploadCalls, hasLength(1));
    expect(dropbox.hostedHandles, isEmpty, reason: 'en ligne sans trace, elle ne pourrait plus jamais être supprimée');
  });
}
