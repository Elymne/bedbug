import 'package:bedbug/application/l10n/app_localizations_provider.dart';
import 'package:bedbug/application/notifiers/trust_settings.notifier.dart';
import 'package:bedbug/application/screens/home/home_feed/home_feed.notifier.dart';
import 'package:bedbug/application/screens/settings/own_contents_section/own_contents_section.notifier.dart';
import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/infra/gateways/og_metadata/og_metadata/og_metadata.gateway.dart';
import 'package:bedbug/infra/resources/content/content/content.entity.dart';
import 'package:bedbug/infra/resources/content/content/link_content.entity.dart';
import 'package:bedbug/logic/usecases/content/fetch_link_preview/fetch_link_preview.failure.dart';
import 'package:bedbug/logic/usecases/content/fetch_link_preview/fetch_link_preview.params.dart';
import 'package:bedbug/logic/usecases/content/fetch_link_preview/fetch_link_preview.usecase.dart';
import 'package:bedbug/logic/usecases/content/save_content/save_content.failure.dart';
import 'package:bedbug/logic/usecases/content/save_content/save_content.params.dart';
import 'package:bedbug/logic/usecases/content/save_content/save_content.usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [CreatePublishingNotifier].
final createPublishingNotifierProvider = AsyncNotifierProvider.autoDispose<CreatePublishingNotifier, void>(
  CreatePublishingNotifier.new,
);

/// Notifier gérant la publication d'un nouveau contenu, préparation comprise.
///
/// Publier un lien peut prendre quelques secondes, le temps de lire son
/// aperçu sur le réseau. Tout ce travail se fait ici, pendant que l'état est
/// en chargement, pour que la page affiche son écran de chargement du
/// premier au dernier instant. Le résultat est retourné à l'appelant : le
/// contenu enregistré en cas de succès, pour pouvoir l'ouvrir, ou le message
/// d'erreur à afficher. Un succès recharge le fil de la page d'accueil et la
/// liste « Mes posts », où le contenu doit apparaître.
class CreatePublishingNotifier extends AsyncNotifier<void> {
  /// Cas d'usage de sauvegarde d'un contenu.
  late final _saveContentUsecase = ref.read(saveContentUsecaseProvider);

  /// Cas d'usage de lecture de l'aperçu (Open Graph) d'un lien.
  late final _fetchLinkPreviewUsecase = ref.read(fetchLinkPreviewUsecaseProvider);

  @override
  Future<void> build() async {}

  /// Publie [content], déjà complet (contenu texte, média ou dessin).
  ///
  /// - [content] : contenu à publier.
  /// - [uploadedImageIds] : envois des photos envoyées depuis le formulaire, rattachés au contenu publié.
  Future<Either<String, Content>> publish(Content content, {List<String> uploadedImageIds = const []}) async {
    state = const AsyncLoading();
    final result = await _save(content, uploadedImageIds: uploadedImageIds);
    state = const AsyncData(null);
    return result;
  }

  /// Lit l'aperçu du lien [url] s'il est de confiance, puis publie le contenu lien construit à partir de lui.
  ///
  /// Lire l'aperçu, c'est contacter le site du lien sans que l'auteur ait
  /// rien ouvert : ce n'est fait que pour un domaine de sa whitelist de
  /// liens. Sinon, le lien est publié sans aperçu.
  ///
  /// - [url] : adresse du lien partagé.
  /// - [buildContent] : construit le contenu à partir de l'aperçu lu.
  Future<Either<String, Content>> publishLink({
    required String url,
    required LinkContent Function(OgMetadata ogMetadata) buildContent,
  }) async {
    state = const AsyncLoading();
    final trustSettings = await ref.read(trustSettingsNotifierProvider.future);
    final preview = await _fetchLinkPreviewUsecase(
      FetchLinkPreviewParams(rawUrl: url, policy: trustSettings.linkPolicy),
    );
    final ogMetadata = preview.fold(
      onFailure: (FetchLinkPreviewFailure failure) => const OgMetadata(),
      onSuccess: (OgMetadata metadata) => metadata,
    );
    final result = await _save(buildContent(ogMetadata));
    state = const AsyncData(null);
    return result;
  }

  /// Enregistre [content] et retourne le contenu enregistré, ou le message d'erreur à afficher.
  ///
  /// - [content] : contenu à enregistrer.
  /// - [uploadedImageIds] : envois des photos envoyées depuis le formulaire, rattachés au contenu enregistré.
  Future<Either<String, Content>> _save(Content content, {List<String> uploadedImageIds = const []}) async {
    final result = await _saveContentUsecase(SaveContentParams(content: content, uploadedImageIds: uploadedImageIds));
    return result.fold(
      onFailure: (SaveContentFailure failure) {
        final message = switch (failure) {
          SaveContentFailure.storageError => ref.l10n.homeGetContentsStorageError,
          SaveContentFailure.unknown => ref.l10n.createSaveError,
          SaveContentFailure.invalidContent => ref.l10n.createInvalidContentError,
        };
        return Left(message);
      },
      onSuccess: (Content savedContent) {
        ref.invalidate(homeFeedNotifierProvider);
        ref.invalidate(ownContentsSectionNotifierProvider);
        return Right(savedContent);
      },
    );
  }
}
