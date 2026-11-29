import 'dart:async';

import 'package:bedbug/application/l10n/app_localizations_provider.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/core/notifier/notifier_state.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.failure.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.params.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.params.dart';
import 'package:bedbug/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.failure.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.result.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/verify_image_host_accounts/verify_image_host_accounts.usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [ImageHostsSectionNotifier].
final imageHostsSectionNotifierProvider =
    AsyncNotifierProvider.autoDispose<ImageHostsSectionNotifier, ImageHostsSectionState>(ImageHostsSectionNotifier.new);

/// Notifier de la page des hébergeurs d'images : les comptes associés, leur connexion et leur déconnexion.
///
/// Après chaque connexion ou déconnexion, les hébergeurs sont relus en entier : la page montre toujours ce qui est
/// réellement gardé sur l'appareil. À l'ouverture, les comptes sont aussi vérifiés auprès de leur hébergeur, sans
/// faire attendre la page : un jeton retiré entre-temps fait passer la tuile en « connexion expirée ».
class ImageHostsSectionNotifier extends AsyncNotifier<ImageHostsSectionState> {
  /// Cas d'usage de lecture des hébergeurs et de leurs comptes.
  late final _getImageHostsUsecase = ref.read(getImageHostsUsecaseProvider);

  /// Cas d'usage de connexion à un hébergeur.
  late final _connectImageHostUsecase = ref.read(connectImageHostUsecaseProvider);

  /// Cas d'usage de déconnexion d'un hébergeur.
  late final _disconnectImageHostUsecase = ref.read(disconnectImageHostUsecaseProvider);

  /// Cas d'usage de vérification des comptes auprès de leur hébergeur.
  late final _verifyImageHostAccountsUsecase = ref.read(verifyImageHostAccountsUsecaseProvider);

  @override
  Future<ImageHostsSectionState> build() async {
    final loaded = await _load();
    unawaited(_verify());
    return loaded;
  }

  /// Ouvre la page de connexion de l'hébergeur [kind], puis affiche le compte associé.
  ///
  /// L'hébergeur est marqué en cours de connexion le temps que l'utilisateur termine sur sa page. Une page fermée
  /// sans aller au bout ne montre aucun message : c'est l'utilisateur qui a renoncé.
  ///
  /// - [kind] : hébergeur auquel se connecter.
  Future<void> connect(ImageHostKind kind) async {
    final current = state.requireValue;
    state = AsyncData(ImageHostsSectionState(hosts: current.hosts, connectingKind: kind));

    final result = await _connectImageHostUsecase(ConnectImageHostParams(kind: kind));
    final failureMessage = result.left == null ? null : _connectFailureMessage(result.left!);
    if (!ref.mounted) {
      return;
    }
    final reloaded = await _load();
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(
      ImageHostsSectionState(hosts: reloaded.hosts, failureMessage: failureMessage ?? reloaded.failureMessage),
    );
  }

  /// Oublie le compte associé à l'hébergeur [kind].
  ///
  /// - [kind] : hébergeur dont le compte est oublié.
  Future<void> disconnect(ImageHostKind kind) async {
    final result = await _disconnectImageHostUsecase(DisconnectImageHostParams(kind: kind));
    if (!ref.mounted) {
      return;
    }
    final reloaded = await _load();
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(
      ImageHostsSectionState(
        hosts: reloaded.hosts,
        failureMessage: result.isFailure ? ref.l10n.imageHostDisconnectError : reloaded.failureMessage,
      ),
    );
  }

  /// Vérifie les comptes auprès de leur hébergeur, puis relit les hébergeurs si un compte a été marqué expiré.
  ///
  /// Un échec de la vérification n'est pas montré : la page garde ce qu'elle affichait. Une connexion en cours reste
  /// marquée comme telle.
  Future<void> _verify() async {
    final result = await _verifyImageHostAccountsUsecase(const NoParams());
    if (!ref.mounted || (result.right ?? 0) == 0) {
      return;
    }
    final reloaded = await _load();
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(
      ImageHostsSectionState(
        hosts: reloaded.hosts,
        connectingKind: state.value?.connectingKind,
        failureMessage: reloaded.failureMessage,
      ),
    );
  }

  /// Lit les hébergeurs et leurs comptes.
  Future<ImageHostsSectionState> _load() async {
    final result = await _getImageHostsUsecase(const NoParams());
    return result.fold(
      onFailure: (GetImageHostsFailure failure) {
        final message = switch (failure) {
          GetImageHostsFailure.invalidData => ref.l10n.homeGetContentsInvalidData,
          GetImageHostsFailure.storageError => ref.l10n.homeGetContentsStorageError,
          GetImageHostsFailure.unknown => ref.l10n.homeGetContentsUnknown,
        };
        return ImageHostsSectionState(hosts: const [], failureMessage: message);
      },
      onSuccess: (List<ImageHostOverview> hosts) => ImageHostsSectionState(hosts: hosts),
    );
  }

  /// Retourne le message à afficher pour l'échec de connexion [failure], ou `null` si rien n'est à signaler.
  ///
  /// - [failure] : échec de la connexion.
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

/// État de la page des hébergeurs d'images.
class ImageHostsSectionState extends NotifierState {
  /// Crée un [ImageHostsSectionState].
  ///
  /// - [hosts] : hébergeurs connus de l'app, avec leur compte.
  /// - [connectingKind] : hébergeur dont la page de connexion est ouverte, `null` sinon.
  /// - [failureMessage] : message d'erreur éventuel.
  ImageHostsSectionState({required this.hosts, this.connectingKind, super.failureMessage});

  /// Hébergeurs connus de l'app, avec leur compte.
  final List<ImageHostOverview> hosts;

  /// Hébergeur dont la page de connexion est ouverte, `null` sinon.
  final ImageHostKind? connectingKind;
}
