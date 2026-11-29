import 'package:bedbug/application/l10n/app_localizations_provider.dart';
import 'package:bedbug/application/screens/create/create_form/create_form.notifier.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/core/notifier/notifier_state.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.failure.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.params.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.result.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.failure.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.params.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [MediaUploadButtonNotifier].
final mediaUploadButtonNotifierProvider =
    AsyncNotifierProvider.autoDispose<MediaUploadButtonNotifier, MediaUploadButtonState>(MediaUploadButtonNotifier.new);

/// Notifier du bouton d'envoi de photo de l'écran de création : l'hébergeur utilisable, et l'envoi lui-même.
///
/// Une photo ne part que du compte de l'utilisateur. Sans compte utilisable, le bouton laisse place à un lien vers la
/// page des hébergeurs. L'état est en chargement pendant tout l'envoi : galerie, nettoyage, puis envoi chez
/// l'hébergeur. Une photo envoyée est ajoutée aux médias du [CreateFormNotifier], qui la suit jusqu'à la publication.
/// Un jeton refusé pendant l'envoi propose de se reconnecter sur place, sans quitter le formulaire.
class MediaUploadButtonNotifier extends AsyncNotifier<MediaUploadButtonState> {
  /// Cas d'usage de lecture des hébergeurs et de leurs comptes.
  late final _getImageHostsUsecase = ref.read(getImageHostsUsecaseProvider);

  /// Cas d'usage d'envoi d'une photo chez l'hébergeur.
  late final _uploadImageUsecase = ref.read(uploadImageUsecaseProvider);

  /// Cas d'usage de connexion à un hébergeur, pour se reconnecter quand le jeton est refusé.
  late final _connectImageHostUsecase = ref.read(connectImageHostUsecaseProvider);

  @override
  Future<MediaUploadButtonState> build() async {
    return _load();
  }

  /// Fait choisir une photo, l'envoie chez l'hébergeur connecté, puis l'ajoute aux médias du formulaire.
  ///
  /// Un compte qui s'avère déconnecté ou expiré pendant l'envoi fait relire les hébergeurs : le lien vers leur page
  /// remplace alors le bouton. Un compte expiré propose en plus de se reconnecter tout de suite ([reconnect]).
  Future<void> upload() async {
    final current = state.requireValue;
    final kind = current.connectedKind;
    if (kind == null) {
      return;
    }
    state = const AsyncLoading();

    final result = await _uploadImageUsecase(UploadImageParams(kind: kind));
    if (!ref.mounted) {
      return;
    }
    final uploadedImage = result.right;
    if (uploadedImage != null) {
      ref.read(createFormNotifierProvider.notifier).addUploadedImage(uploadedImage);
      state = AsyncData(MediaUploadButtonState(isAnyHostAvailable: current.isAnyHostAvailable, connectedKind: kind));
      return;
    }

    final failure = result.left!;
    final isAccountLost =
        failure == UploadImageFailure.notConnected || failure == UploadImageFailure.reconnectionRequired;
    var reloaded = current;
    if (isAccountLost) {
      reloaded = await _load();
      if (!ref.mounted) {
        return;
      }
    }
    state = AsyncData(
      MediaUploadButtonState(
        isAnyHostAvailable: reloaded.isAnyHostAvailable,
        connectedKind: reloaded.connectedKind,
        reconnectionKind: failure == UploadImageFailure.reconnectionRequired ? kind : null,
        failureMessage: _uploadFailureMessage(failure),
      ),
    );
  }

  /// Ouvre la page de connexion de l'hébergeur [kind], puis relit les hébergeurs.
  ///
  /// Proposé quand l'hébergeur a refusé le jeton pendant un envoi. L'utilisateur reste sur le formulaire : une fois
  /// reconnecté, le bouton d'envoi revient. Une page fermée sans aller au bout ne montre aucun message.
  ///
  /// - [kind] : hébergeur auquel se reconnecter.
  Future<void> reconnect(ImageHostKind kind) async {
    state = const AsyncLoading();
    final result = await _connectImageHostUsecase(ConnectImageHostParams(kind: kind));
    if (!ref.mounted) {
      return;
    }
    final reloaded = await _load();
    if (!ref.mounted) {
      return;
    }
    final failure = result.left;
    state = AsyncData(
      MediaUploadButtonState(
        isAnyHostAvailable: reloaded.isAnyHostAvailable,
        connectedKind: reloaded.connectedKind,
        failureMessage: failure == null ? null : _connectFailureMessage(failure),
      ),
    );
  }

  /// Lit les hébergeurs et retient le premier dont le compte est utilisable.
  ///
  /// Des hébergeurs illisibles masquent simplement l'envoi : les adresses collées à la main restent possibles.
  Future<MediaUploadButtonState> _load() async {
    final result = await _getImageHostsUsecase(const NoParams());
    final hosts = result.right ?? const <ImageHostOverview>[];
    final available = hosts.where((host) => host.isAvailable);
    final connected = available.where((host) => host.account != null && !host.isExpired);
    return MediaUploadButtonState(
      isAnyHostAvailable: available.isNotEmpty,
      connectedKind: connected.isEmpty ? null : connected.first.kind,
    );
  }

  /// Retourne le message à afficher pour l'échec d'envoi [failure], ou `null` si rien n'est à signaler.
  ///
  /// Un jeton refusé n'a pas de message : la popup de reconnexion l'explique.
  ///
  /// - [failure] : échec de l'envoi.
  String? _uploadFailureMessage(UploadImageFailure failure) {
    return switch (failure) {
      UploadImageFailure.cancelled => null,
      UploadImageFailure.unavailable => ref.l10n.imageHostUnavailable,
      UploadImageFailure.notConnected => ref.l10n.createMediaUploadNoAccount,
      UploadImageFailure.reconnectionRequired => null,
      UploadImageFailure.accessDenied => ref.l10n.createMediaUploadAccessDenied,
      UploadImageFailure.unreadableImage => ref.l10n.createMediaUploadUnreadable,
      UploadImageFailure.network => ref.l10n.imageHostNetworkError,
      UploadImageFailure.rateLimited => ref.l10n.imageHostRateLimitedError,
      UploadImageFailure.rejected => ref.l10n.createMediaUploadRejected,
      UploadImageFailure.hostError => ref.l10n.createMediaUploadError,
      UploadImageFailure.storageError => ref.l10n.homeGetContentsStorageError,
      UploadImageFailure.unknown => ref.l10n.createMediaUploadError,
    };
  }

  /// Retourne le message à afficher pour l'échec de reconnexion [failure], ou `null` si rien n'est à signaler.
  ///
  /// - [failure] : échec de la reconnexion.
  String? _connectFailureMessage(ConnectImageHostFailure failure) {
    return switch (failure) {
      ConnectImageHostFailure.cancelled => null,
      ConnectImageHostFailure.unavailable => ref.l10n.imageHostUnavailable,
      ConnectImageHostFailure.network => ref.l10n.imageHostNetworkError,
      ConnectImageHostFailure.rateLimited => ref.l10n.imageHostRateLimitedError,
      ConnectImageHostFailure.hostError => ref.l10n.imageHostConnectError,
      ConnectImageHostFailure.storageError => ref.l10n.homeGetContentsStorageError,
      ConnectImageHostFailure.unknown => ref.l10n.imageHostConnectError,
    };
  }
}

/// État du bouton d'envoi de photo.
class MediaUploadButtonState extends NotifierState {
  /// Crée un [MediaUploadButtonState].
  ///
  /// - [isAnyHostAvailable] : `true` si ce build peut envoyer chez au moins un hébergeur.
  /// - [connectedKind] : hébergeur dont le compte est utilisable, `null` sans compte ou avec un compte expiré.
  /// - [reconnectionKind] : hébergeur qui vient de refuser le jeton, auquel proposer de se reconnecter.
  /// - [failureMessage] : message d'erreur éventuel.
  MediaUploadButtonState({
    required this.isAnyHostAvailable,
    this.connectedKind,
    this.reconnectionKind,
    super.failureMessage,
  });

  /// `true` si ce build peut envoyer chez au moins un hébergeur. Sinon, l'envoi n'est pas proposé du tout.
  final bool isAnyHostAvailable;

  /// Hébergeur dont le compte est utilisable, `null` sans compte ou avec un compte expiré.
  final ImageHostKind? connectedKind;

  /// Hébergeur qui vient de refuser le jeton pendant un envoi, auquel proposer de se reconnecter. `null` sinon.
  final ImageHostKind? reconnectionKind;
}
