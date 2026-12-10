import 'package:bedbug/application/l10n/generated/app_localizations.dart';
import 'package:bedbug/application/screens/settings/image_hosts_section/image_hosts_section.notifier.dart';
import 'package:bedbug/application/style/app_colors.dart';
import 'package:bedbug/application/style/app_icons.dart';
import 'package:bedbug/application/widgets/dialogs/trust_confirm_dialog.widget.dart';
import 'package:bedbug/application/widgets/icons/app_icon.widget.dart';
import 'package:bedbug/application/widgets/snackbars/app_snackbar.dart';
import 'package:bedbug/core/extensions/build_context_x.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Tuile d'un hébergeur d'images : son état pour l'utilisateur, et les actions qui vont avec.
///
/// - indisponible dans ce build : grisée, avec l'explication ;
/// - sans compte : se connecter, ou créer son compte chez l'hébergeur ;
/// - connecté : le pseudo, le lien vers ses photos chez l'hébergeur, et la déconnexion ;
/// - jeton expiré : le pseudo, et la reconnexion.
class ImageHostTile extends ConsumerWidget {
  /// Crée un [ImageHostTile].
  ///
  /// - [host] : hébergeur présenté, avec son compte.
  /// - [isConnecting] : `true` pendant que la page de connexion de l'hébergeur est ouverte.
  const ImageHostTile({super.key, required this.host, required this.isConnecting});

  /// Hébergeur présenté, avec son compte.
  final ImageHostOverview host;

  /// `true` pendant que la page de connexion de l'hébergeur est ouverte.
  final bool isConnecting;

  /// Retourne le nom de l'hébergeur [kind], tel qu'affiché à l'utilisateur.
  ///
  /// - [l10n] : textes de la langue de l'app.
  /// - [kind] : hébergeur nommé.
  static String nameOf(AppLocalizations l10n, ImageHostKind kind) {
    return switch (kind) {
      ImageHostKind.dropbox => l10n.imageHostDropboxName,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.loc;
    final name = nameOf(l10n, host.kind);
    final account = host.account;

    final status = switch (host) {
      ImageHostOverview(isAvailable: false) => l10n.imageHostUnavailable,
      ImageHostOverview(account: null) => l10n.imageHostNotConnected,
      ImageHostOverview(isExpired: true) => l10n.imageHostExpired(account!.username),
      _ => l10n.imageHostConnectedAs(account!.username),
    };

    void connect() {
      ref.read(imageHostsSectionNotifierProvider.notifier).connect(host.kind);
    }

    Widget connectIcon = const AppIcon(AppIcons.person);
    if (isConnecting) {
      connectIcon = const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2));
    }
    final connectButton = FilledButton.icon(
      onPressed: host.isAvailable && !isConnecting ? connect : null,
      icon: connectIcon,
      label: Text(account == null ? l10n.imageHostConnectButton : l10n.imageHostReconnectButton),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          name,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: host.isAvailable ? AppColors.onLight : AppColors.disabled,
          ),
        ),
        Text(status, style: const TextStyle(fontSize: 13, color: AppColors.disabled)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (account == null || host.isExpired) connectButton,
            if (account == null)
              TextButton(
                onPressed: host.isAvailable ? () => _open(context, host.signUpUrl) : null,
                child: Text(l10n.imageHostSignUpButton),
              ),
            if (host.accountUrl != null)
              TextButton.icon(
                onPressed: () => _open(context, host.accountUrl!),
                icon: const AppIcon(AppIcons.link),
                label: Text(l10n.imageHostAccountLink),
              ),
            if (account != null)
              TextButton(
                onPressed: () => _disconnect(context, ref, name),
                child: Text(l10n.imageHostDisconnectButton, style: const TextStyle(color: AppColors.failure)),
              ),
          ],
        ),
      ],
    );
  }

  /// Ouvre [url], une page de l'hébergeur, dans le navigateur.
  ///
  /// L'adresse vient de l'app, pas d'un contenu reçu : elle n'a pas à passer par les listes de domaines.
  ///
  /// - [context] : contexte de la tuile, pour signaler un échec.
  /// - [url] : page de l'hébergeur à ouvrir.
  Future<void> _open(BuildContext context, Uri url) async {
    final isOpened = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!isOpened && context.mounted) {
      AppSnackbar.showError(context, context.loc.linkOpenError);
    }
  }

  /// Demande confirmation, puis oublie le compte de l'hébergeur.
  ///
  /// - [context] : contexte de la tuile, pour ouvrir la popup.
  /// - [ref] : accès au notifier de la page.
  /// - [name] : nom de l'hébergeur, cité dans la popup.
  Future<void> _disconnect(BuildContext context, WidgetRef ref, String name) async {
    final l10n = context.loc;
    final isConfirmed = await TrustConfirmDialog.show(
      context,
      title: l10n.imageHostDisconnectTitle(name),
      body: l10n.imageHostDisconnectBody,
      confirmLabel: l10n.imageHostDisconnectButton,
    );
    if (!isConfirmed) {
      return;
    }
    await ref.read(imageHostsSectionNotifierProvider.notifier).disconnect(host.kind);
  }
}
