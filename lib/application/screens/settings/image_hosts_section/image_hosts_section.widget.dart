import 'package:bedbug/application/screens/settings/image_host_tile/image_host_tile.widget.dart';
import 'package:bedbug/application/screens/settings/image_hosts_section/image_hosts_section.notifier.dart';
import 'package:bedbug/application/style/app_colors.dart';
import 'package:bedbug/application/widgets/snackbars/app_snackbar.dart';
import 'package:bedbug/core/extensions/build_context_x.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Page des hébergeurs d'images : où l'utilisateur associe son propre compte pour publier des photos.
///
/// Rappelle d'abord le principe : les photos partent du compte de l'utilisateur, chez un hébergeur qui les modère, et
/// disparaissent de chez lui quand le post est supprimé. Puis une tuile par hébergeur, pour s'y connecter, créer son
/// compte, retrouver ses photos ou se déconnecter.
class ImageHostsSection extends ConsumerWidget {
  /// Crée un [ImageHostsSection].
  const ImageHostsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.loc;
    final imageHostsSectionNotifierWatcher = ref.watch(imageHostsSectionNotifierProvider);

    ref.listen(imageHostsSectionNotifierProvider, (previous, next) {
      if (next.isLoading) return;
      final failureMessage = next.value?.failureMessage;
      if (failureMessage != null) {
        AppSnackbar.showError(context, failureMessage);
      }
    });

    return imageHostsSectionNotifierWatcher.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Text(l10n.homeGetContentsUnknown),
      data: (state) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 24,
          children: [
            Text(l10n.imageHostsDescription, style: const TextStyle(fontSize: 14, color: AppColors.disabled)),
            for (final host in state.hosts) ImageHostTile(host: host, isConnecting: state.connectingKind == host.kind),
          ],
        );
      },
    );
  }
}
