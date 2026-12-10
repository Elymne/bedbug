import 'dart:typed_data';

import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.gateway.dart';
import 'package:bedbug/infra/resources/content/content/media_file_format.enum.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';

/// Faux hébergeur Dropbox, en mémoire, pour tester les use cases sans réseau ni page de connexion.
///
/// Ses réglages sont modifiables en cours de test, pour simuler un hébergeur qui tombe puis revient entre deux
/// lancements de l'app.
class FakeImageHostGateway implements ImageHostGateway {
  /// Crée un [FakeImageHostGateway].
  ///
  /// - [isAvailableInBuild] : réponse de [isAvailable].
  /// - [connectedAccount] : compte rendu par [connect].
  /// - [connectError] : raison de l'échec de [connect], `null` pour qu'elle réussisse.
  /// - [outage] : raison de l'échec de toute demande envoyée à l'hébergeur, `null` quand il répond.
  /// - [deleteErrors] : raison de l'échec de [delete] pour certains codes de suppression, les autres réussissant.
  /// - [uploadError] : raison de l'échec de [upload], `null` pour qu'il réussisse.
  /// - [verifyError] : raison de l'échec de [verify], `null` pour que le jeton soit accepté.
  FakeImageHostGateway({
    this.isAvailableInBuild = true,
    this.connectedAccount,
    this.connectError,
    this.outage,
    Map<String, ImageHostErrorReason>? deleteErrors,
    this.uploadError,
    this.verifyError,
  }) : deleteErrors = deleteErrors ?? {};

  /// Réponse de [isAvailable].
  bool isAvailableInBuild;

  /// Compte rendu par [connect].
  ImageHostAccount? connectedAccount;

  /// Raison de l'échec de [connect], `null` pour qu'elle réussisse.
  ImageHostErrorReason? connectError;

  /// Raison de l'échec de toute demande envoyée à l'hébergeur ([verify], [upload], [delete]), `null` quand il répond.
  ImageHostErrorReason? outage;

  /// Raison de l'échec de [delete] pour certains codes de suppression, les autres réussissant.
  final Map<String, ImageHostErrorReason> deleteErrors;

  /// Raison de l'échec de [upload], `null` pour qu'il réussisse.
  ImageHostErrorReason? uploadError;

  /// Raison de l'échec de [verify], `null` pour que le jeton soit accepté.
  ImageHostErrorReason? verifyError;

  /// Comptes reçus par [verify], dans l'ordre, échecs compris.
  final List<ImageHostAccount> verifyCalls = [];

  /// Codes de suppression reçus par [delete], dans l'ordre, échecs compris.
  final List<String> deleteCalls = [];

  /// Images reçues par [upload], dans l'ordre, échecs compris.
  final List<Uint8List> uploadCalls = [];

  /// Codes de suppression des images encore en ligne chez ce faux hébergeur.
  final Set<String> hostedHandles = {};

  @override
  ImageHostKind get kind {
    return ImageHostKind.dropbox;
  }

  @override
  bool isAvailable() {
    return isAvailableInBuild;
  }

  @override
  Future<ImageHostAccount> connect() async {
    if (connectError != null) {
      throw ImageHostException('FakeImageHostGateway', 'échec simulé', reason: connectError!);
    }
    return connectedAccount!;
  }

  @override
  Uri signUpUrl() {
    return Uri.parse('https://www.dropbox.com/register');
  }

  @override
  Uri accountUrl(ImageHostAccount account) {
    return Uri.parse('https://www.dropbox.com/home');
  }

  /// Raison de l'échec de [refresh], `null` pour qu'il réussisse.
  ImageHostErrorReason? refreshError;

  /// Comptes reçus par [refresh], dans l'ordre, échecs compris.
  final List<ImageHostAccount> refreshCalls = [];

  @override
  Future<ImageHostAccount> refresh(ImageHostAccount account) async {
    refreshCalls.add(account);
    final error = outage ?? refreshError;
    if (error != null) {
      throw ImageHostException('FakeImageHostGateway', 'échec simulé', reason: error);
    }
    return account.copyWith(
      accessToken: 'refreshed-${refreshCalls.length}',
      accessTokenExpiresAt: DateTime.now().add(const Duration(hours: 4)),
    );
  }

  @override
  Future<void> verify(ImageHostAccount account) async {
    verifyCalls.add(account);
    final error = outage ?? verifyError;
    if (error != null) {
      throw ImageHostException('FakeImageHostGateway', 'échec simulé', reason: error);
    }
  }

  @override
  Future<HostedImage> upload(ImageHostAccount account, Uint8List bytes, MediaFileFormat format) async {
    uploadCalls.add(bytes);
    final error = outage ?? uploadError;
    if (error != null) {
      throw ImageHostException('FakeImageHostGateway', 'échec simulé', reason: error);
    }
    final handle = 'delete-${uploadCalls.length}';
    hostedHandles.add(handle);
    return HostedImage(
      url: 'https://dl.dropboxusercontent.com/${uploadCalls.length}.${format.extension}',
      deleteHandle: handle,
    );
  }

  @override
  Future<void> delete(ImageHostAccount account, String deleteHandle) async {
    deleteCalls.add(deleteHandle);
    final error = outage ?? deleteErrors[deleteHandle];
    if (error != null) {
      throw ImageHostException('FakeImageHostGateway', 'échec simulé', reason: error);
    }
    hostedHandles.remove(deleteHandle);
  }
}
