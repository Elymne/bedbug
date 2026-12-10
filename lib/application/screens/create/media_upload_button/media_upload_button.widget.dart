import 'package:bedbug/application/router/app_router.dart';
import 'package:bedbug/application/screens/create/create_form/create_form.notifier.dart';
import 'package:bedbug/application/screens/create/media_upload_button/media_upload_button.notifier.dart';
import 'package:bedbug/application/style/app_colors.dart';
import 'package:bedbug/application/style/app_icons.dart';
import 'package:bedbug/application/widgets/dialogs/trust_confirm_dialog.widget.dart';
import 'package:bedbug/application/widgets/icons/app_icon.widget.dart';
import 'package:bedbug/application/widgets/snackbars/app_snackbar.dart';
import 'package:bedbug/core/extensions/build_context_x.dart';
import 'package:bedbug/infra/resources/content/content/content.config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:reactive_forms/reactive_forms.dart';

/// Envoi d'une photo de la galerie depuis l'écran de création, chez l'hébergeur de l'utilisateur.
///
/// Avec un compte utilisable : un bouton, désactivé pendant l'envoi ou quand les médias sont au complet. Sans compte,
/// ou avec un compte expiré : un lien vers la page des hébergeurs, relue au retour. Rien quand ce build ne connaît
/// aucun hébergeur : seules les adresses collées à la main restent possibles.
///
/// Quand l'hébergeur refuse le jeton pendant un envoi, une popup propose de se reconnecter tout de suite, sans quitter
/// le formulaire.
class MediaUploadButton extends ConsumerWidget {
  /// Crée un [MediaUploadButton].
  const MediaUploadButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.loc;
    final mediaUploadButtonNotifierWatcher = ref.watch(mediaUploadButtonNotifierProvider);

    ref.listen(mediaUploadButtonNotifierProvider, (previous, next) async {
      if (next.isLoading) return;
      final failureMessage = next.value?.failureMessage;
      if (failureMessage != null) {
        AppSnackbar.showError(context, failureMessage);
      }
      final reconnectionKind = next.value?.reconnectionKind;
      if (reconnectionKind == null) {
        return;
      }
      final isConfirmed = await TrustConfirmDialog.show(
        context,
        title: l10n.createMediaUploadReconnectTitle,
        body: l10n.createMediaUploadReconnect,
        confirmLabel: l10n.imageHostReconnectButton,
      );
      if (!isConfirmed || !context.mounted) {
        return;
      }
      await ref.read(mediaUploadButtonNotifierProvider.notifier).reconnect(reconnectionKind);
    });

    final state = mediaUploadButtonNotifierWatcher.value;
    if (state == null || !state.isAnyHostAvailable) {
      return const SizedBox.shrink();
    }

    final isLoading = mediaUploadButtonNotifierWatcher.isLoading;
    if (state.connectedKind == null) {
      /// Ouvre la page des hébergeurs, puis relit les comptes au retour.
      Future<void> openImageHosts() async {
        await context.push(settingsImageHostsPath);
        if (!context.mounted) {
          return;
        }
        ref.invalidate(mediaUploadButtonNotifierProvider);
      }

      return Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              l10n.createMediaUploadNoAccount,
              style: const TextStyle(fontSize: 13, color: AppColors.disabled),
            ),
          ),
          TextButton(onPressed: isLoading ? null : openImageHosts, child: Text(l10n.createMediaUploadConnectLink)),
        ],
      );
    }

    Widget icon = const AppIcon(AppIcons.image, color: AppColors.primary);
    if (isLoading) {
      icon = const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2));
    }
    return ReactiveValueListenableBuilder<List<String>>(
      formControl: ref.read(createFormNotifierProvider.notifier).mediaUrlsControl,
      builder: (context, control, child) {
        final isFull = (control.value?.length ?? 0) >= maxMediaPerContent;
        return OutlinedButton.icon(
          onPressed: isLoading || isFull ? null : ref.read(mediaUploadButtonNotifierProvider.notifier).upload,
          icon: icon,
          label: Text(l10n.createMediaUploadButton),
        );
      },
    );
  }
}
