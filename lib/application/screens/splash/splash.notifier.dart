import 'dart:async';

import 'package:bedbug/application/notifiers/local_signature.notifier.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/core/notifier/notifier_state.dart';
import 'package:bedbug/logic/usecases/image_host/forget_previous_install_accounts/forget_previous_install_accounts.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.usecase.dart';
import 'package:bedbug/logic/usecases/trust/delete_untrusted_contents/delete_untrusted_contents.usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [SplashNotifier].
final splashNotifierProvider = AsyncNotifierProvider<SplashNotifier, SplashState>(SplashNotifier.new);

/// Notifier gérant l'état du splashscreen.
class SplashNotifier extends AsyncNotifier<SplashState> {
  @override
  Future<SplashState> build() async {
    final localSignature = await ref.read(localSignatureNotifierProvider.future);
    // Rattrape une suppression en échec, et les contenus gardés avant que les domaines inconnus soient supprimés.
    await ref.read(deleteUntrustedContentsUsecaseProvider)(const NoParams());
    // Une installation neuve ne doit pas retrouver le compte d'hébergeur d'une précédente (Keychain iOS).
    await ref.read(forgetPreviousInstallAccountsUsecaseProvider)(const NoParams());
    // Supprime chez l'hébergeur les photos qui ne servent plus. Sans attendre : la purge passe par le réseau, et un
    // hébergeur lent ne doit pas retarder le démarrage. Ce qui échoue sera retenté au prochain démarrage.
    unawaited(ref.read(purgeOrphanHostedImagesUsecaseProvider)(const NoParams()));
    await Future<void>.delayed(const Duration(seconds: 4));

    // Une lecture en échec ne dit pas que la signature manque : envoyer sur la
    // création risquerait de remplacer une signature qui existe bien.
    final isSignatureMissing = localSignature.signature == null && localSignature.failureMessage == null;
    return SplashState(isSignatureMissing: isSignatureMissing);
  }
}

/// État du [SplashNotifier].
class SplashState extends NotifierState {
  /// Crée un [SplashState].
  ///
  /// - [isSignatureMissing] : `true` si l'appareil n'a encore aucune signature.
  /// - [failureMessage] : message d'erreur éventuel.
  SplashState({this.isSignatureMissing = false, super.failureMessage});

  /// Indique que l'appareil n'a encore aucune signature, à créer avant d'aller plus loin.
  final bool isSignatureMissing;
}
