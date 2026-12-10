import 'dart:async';

import 'package:bedbug/application/l10n/app_localizations_provider.dart';
import 'package:bedbug/application/screens/home/home_feed/home_feed.notifier.dart';
import 'package:bedbug/application/screens/settings/own_contents_section/own_contents_section.notifier.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/logic/usecases/content/delete_own_content/delete_own_content.failure.dart';
import 'package:bedbug/logic/usecases/content/delete_own_content/delete_own_content.params.dart';
import 'package:bedbug/logic/usecases/content/delete_own_content/delete_own_content.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [DeleteContentButtonNotifier].
final deleteContentButtonNotifierProvider = AsyncNotifierProvider<DeleteContentButtonNotifier, void>(
  DeleteContentButtonNotifier.new,
);

/// Notifier gérant la suppression d'un contenu publié par l'utilisateur.
///
/// Partagé entre la page de détail et la liste « Mes posts » des options.
/// Son état ne porte que le chargement en cours (pour désactiver les
/// boutons) : le résultat est retourné directement à l'appelant, qui est le
/// seul à savoir quoi afficher (fermer la page de détail, ou rester sur la
/// liste).
class DeleteContentButtonNotifier extends AsyncNotifier<void> {
  /// Cas d'usage de suppression d'un contenu de l'utilisateur.
  late final _deleteOwnContentUsecase = ref.read(deleteOwnContentUsecaseProvider);

  /// Cas d'usage de suppression, chez leur hébergeur, des photos qui ne servent plus.
  late final _purgeOrphanHostedImagesUsecase = ref.read(purgeOrphanHostedImagesUsecaseProvider);

  @override
  Future<void> build() async {}

  /// Supprime le contenu [contentId] et retourne `null` en cas de succès, ou le message d'erreur à afficher.
  ///
  /// En cas de succès, la liste « Mes posts » et le fil de la home page sont
  /// rechargés pour ne plus afficher le contenu supprimé. Les photos du post sont aussitôt
  /// supprimées chez leur hébergeur, sans attendre : sans réseau, la purge du prochain démarrage s'en charge.
  ///
  /// - [contentId] : identifiant du contenu à supprimer.
  Future<String?> delete(String contentId) async {
    state = const AsyncLoading();
    final result = await _deleteOwnContentUsecase(DeleteOwnContentParams(contentId: contentId));
    state = const AsyncData(null);

    return result.fold(
      onFailure: (DeleteOwnContentFailure failure) {
        return switch (failure) {
          DeleteOwnContentFailure.notFound => ref.l10n.deleteContentNotFound,
          DeleteOwnContentFailure.notOwned => ref.l10n.deleteContentNotOwned,
          DeleteOwnContentFailure.storageError => ref.l10n.homeGetContentsStorageError,
          DeleteOwnContentFailure.unknown => ref.l10n.deleteContentError,
        };
      },
      onSuccess: (_) {
        ref.invalidate(ownContentsSectionNotifierProvider);
        ref.invalidate(homeFeedNotifierProvider);
        unawaited(_purgeOrphanHostedImagesUsecase(const NoParams()));
        return null;
      },
    );
  }
}
