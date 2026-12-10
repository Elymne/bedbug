import 'package:bedbug/application/l10n/generated/app_localizations.dart';
import 'package:bedbug/application/notifiers/search_results.notifier.dart';
import 'package:bedbug/application/router/error_route_page.widget.dart';
import 'package:bedbug/application/screens/avatar_picker/avatar_picker.screen.dart';
import 'package:bedbug/application/screens/content_detail/drawing_content_detail.screen.dart';
import 'package:bedbug/application/screens/content_detail/link_content_detail.screen.dart';
import 'package:bedbug/application/screens/content_detail/media_content_detail.screen.dart';
import 'package:bedbug/application/screens/content_detail/text_content_detail.screen.dart';
import 'package:bedbug/application/screens/create/create.screen.dart';
import 'package:bedbug/application/screens/drawing_editor/drawing_editor.screen.dart';
import 'package:bedbug/application/screens/drawing_format/drawing_format.screen.dart';
import 'package:bedbug/application/screens/drawing_viewer/drawing_viewer.screen.dart';
import 'package:bedbug/application/screens/exchange/exchange.screen.dart';
import 'package:bedbug/application/screens/exchange_logs/exchange_logs.screen.dart';
import 'package:bedbug/application/screens/home/home.screen.dart';
import 'package:bedbug/application/screens/media_viewer/media_viewer.screen.dart';
import 'package:bedbug/application/screens/search/search.screen.dart';
import 'package:bedbug/application/screens/search_results/search_results.screen.dart';
import 'package:bedbug/application/screens/select_options/select_options.screen.dart';
import 'package:bedbug/application/screens/settings/debug_section/debug_section.widget.dart';
import 'package:bedbug/application/screens/settings/exchange_stats_section/exchange_stats_section.widget.dart';
import 'package:bedbug/application/screens/settings/image_hosts_section/image_hosts_section.widget.dart';
import 'package:bedbug/application/screens/settings/language_section/language_section.widget.dart';
import 'package:bedbug/application/screens/settings/own_contents_section/own_contents_section.widget.dart';
import 'package:bedbug/application/screens/settings/publishing_section/publishing_section.widget.dart';
import 'package:bedbug/application/screens/settings/settings.screen.dart';
import 'package:bedbug/application/screens/settings/settings_section.screen.dart';
import 'package:bedbug/application/screens/settings/signature_section/signature_section.widget.dart';
import 'package:bedbug/application/screens/settings/storage_section/storage_section.widget.dart';
import 'package:bedbug/application/screens/settings/trust_section/trust_section.widget.dart';
import 'package:bedbug/application/screens/signature/signature.screen.dart';
import 'package:bedbug/application/screens/signature_setup/signature_setup.screen.dart';
import 'package:bedbug/application/screens/splash/splash.screen.dart';
import 'package:bedbug/application/screens/tag_picker/tag_picker.screen.dart';
import 'package:bedbug/core/extensions/build_context_x.dart';
import 'package:bedbug/infra/resources/content/content/content.entity.dart';
import 'package:bedbug/infra/resources/content/content/drawing_content.entity.dart';
import 'package:bedbug/infra/resources/content/content/link_content.entity.dart';
import 'package:bedbug/infra/resources/content/content/media_content.entity.dart';
import 'package:bedbug/infra/resources/content/content/tag.enum.dart';
import 'package:bedbug/infra/resources/content/content/text_content.entity.dart';
import 'package:bedbug/infra/resources/content/drawing/drawing.value_object.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Chemin vers le splashscreen (page de démarrage de l'application).
const String splashPath = '/splash';

/// Chemin vers la page d'accueil.
const String homePath = '/home';

/// Chemin vers la page de création de contenu.
const String createPath = '/create';

/// Chemin vers la page d'activation de l'échange entre téléphones.
const String exchangePath = '/exchange';

/// Chemin vers la page des paramètres.
const String settingsPath = '/settings';

/// Chemin vers la page de modification de la signature.
const String settingsSignaturePath = '/settings/signature';

/// Chemin vers la page de choix de la langue.
const String settingsLanguagePath = '/settings/language';

/// Chemin vers la page des réglages de publication.
const String settingsPublishingPath = '/settings/publishing';

/// Chemin vers la page des hébergeurs d'images, où l'utilisateur associe son compte.
const String settingsImageHostsPath = '/settings/image-hosts';

/// Chemin vers la page des domaines autorisés.
const String settingsTrustPath = '/settings/trust';

/// Chemin vers la page de la limite de stockage.
const String settingsStoragePath = '/settings/storage';

/// Chemin vers la page des posts de l'utilisateur.
const String settingsOwnContentsPath = '/settings/own-contents';

/// Chemin vers la page des statistiques d'échange.
const String settingsExchangeStatsPath = '/settings/exchange-stats';

/// Chemin vers la page des outils de debug.
const String settingsDebugPath = '/settings/debug';

/// Chemin vers la page de debug du journal des échanges.
const String exchangeLogsPath = '/settings/exchange-logs';

/// Chemin vers la page de création de la signature, proposée tant que l'appareil n'en a aucune.
const String signatureSetupPath = '/signature-setup';

/// Chemin vers la page de choix d'une icône de profil.
///
/// Déclarée au premier niveau : le formulaire de signature l'ouvre aussi bien
/// depuis les paramètres que depuis la création de la signature, qui ne doit
/// pas empiler la page des paramètres. La page renvoie les frames du bedbug choisi via
/// `context.pop`, à récupérer avec `context.push<List<String>>(avatarPickerPath)`.
const String avatarPickerPath = '/avatar-picker';

/// Chemin vers la page listant les options d'une `AppSelectBox`.
///
/// Les options sont transmises via `extra` (`SelectOptionsParams`), et la
/// valeur choisie est retournée au `pop`.
const String selectOptionsPath = '/select-options';

/// Chemin vers la page de sélection des tags d'un contenu.
///
/// Les tags déjà choisis sont transmis via `extra` (`List<Tag>`), et la
/// sélection est retournée au `pop`, à récupérer avec
/// `context.push<List<Tag>>(tagPickerPath)`.
const String tagPickerPath = '/tag-picker';

/// Chemin vers la page de choix du bedbug d'une réaction.
///
/// Même page que [avatarPickerPath], avec un titre propre aux réactions. Le
/// bedbug choisi (ses frames) est renvoyé via `context.pop`, à récupérer avec
/// `context.push<List<String>>(reactionPickerPath)`.
const String reactionPickerPath = '/reaction-picker';

/// Chemin vers la page de recherche dédiée.
const String searchPath = '/search';

/// Chemin vers la page de résultats de recherche.
///
/// Le critère est transmis en paramètre de requête : [searchFlairParam] pour
/// un flair choisi parmi les suggestions, [searchQueryParam] pour une
/// recherche globale. Une signature choisie ouvre, elle, sa page dédiée
/// ([signaturePath]).
const String searchResultsPath = '/search/results';

/// Paramètre de requête de [searchResultsPath] portant le flair choisi.
const String searchFlairParam = 'flair';

/// Paramètre de requête de [searchResultsPath] portant le texte d'une recherche globale.
const String searchQueryParam = 'q';

/// Préfixe du chemin des pages de signature : `/signatures/<identifiant>`.
///
/// Naviguer avec `context.push('$signaturesPath/${signature.id}')`.
const String signaturesPath = '/signatures';

/// Chemin de la page d'une signature, identifiant en paramètre de chemin.
const String signaturePath = '$signaturesPath/:id';

/// Chemin vers la visionneuse plein écran des médias d'un contenu.
///
/// Les médias et la position de départ sont transmis via `extra`
/// (`MediaViewerParams`).
const String mediaViewerPath = '/media-viewer';

/// Chemin vers l'éditeur de dessin.
///
/// Le dessin à reprendre est transmis via `extra` (`Drawing`), et le dessin
/// validé est retourné au `pop`.
const String drawingEditorPath = '/drawing-editor';

/// Chemin vers le choix de la surface d'un nouveau dessin, avant l'éditeur.
///
/// Le dessin vide à la surface choisie est retourné au `pop`.
const String drawingFormatPath = '/drawing-format';

/// Chemin vers la visionneuse plein écran d'un dessin.
///
/// Le dessin est transmis via `extra` (`DrawingViewerParams`).
const String drawingViewerPath = '/drawing-viewer';

/// Chemin vers la page de détail d'un contenu.
///
/// Le contenu est transmis via `extra` (pas de fetch par id pour l'instant).
const String contentDetailPath = '/content-detail';

/// Durée du fondu entre les pages.
const Duration _fadeDuration = Duration(milliseconds: 400);

/// Construit une [CustomTransitionPage] avec un fondu doux pour [child].
CustomTransitionPage<void> _fadePage(Widget child) {
  return CustomTransitionPage<void>(
    child: child,
    transitionDuration: _fadeDuration,
    transitionsBuilder: (context, animation, _, child) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut),
        child: child,
      );
    },
  );
}

/// Construit la route d'un réglage ouvert depuis le menu des paramètres.
///
/// - [path] : chemin relatif à [settingsPath].
/// - [titleOf] : retourne le titre de la page dans la langue donnée.
/// - [section] : réglage affiché par la page.
GoRoute _settingsSectionRoute(String path, String Function(AppLocalizations l10n) titleOf, Widget section) {
  return GoRoute(
    path: path,
    pageBuilder: (context, state) => _fadePage(SettingsSectionScreen(titleOf: titleOf, child: section)),
  );
}

/// Provider du [GoRouter] de l'application.
///
/// Le router se rafraîchit automatiquement lorsque [_RouterRefreshNotifier] le notifie, ce qui déclanche le redirect.
/// Pour l'instant, le notifier n'écoute rien mais je le garde au cas où.
final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier(ref);
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: splashPath,
    refreshListenable: refreshNotifier,
    redirect: (context, state) => null,
    errorPageBuilder: (context, state) => _fadePage(const ErrorRoutePage(message: 'Page not found')),
    routes: [
      GoRoute(path: splashPath, pageBuilder: (context, state) => _fadePage(const SplashScreen())),
      GoRoute(path: signatureSetupPath, pageBuilder: (context, state) => _fadePage(const SignatureSetupScreen())),
      GoRoute(path: homePath, pageBuilder: (context, state) => _fadePage(const HomeScreen())),
      GoRoute(path: createPath, pageBuilder: (context, state) => _fadePage(const CreateScreen())),
      GoRoute(path: exchangePath, pageBuilder: (context, state) => _fadePage(const ExchangeScreen())),
      GoRoute(
        path: settingsPath,
        pageBuilder: (context, state) => _fadePage(const SettingsScreen()),
        routes: [
          _settingsSectionRoute('signature', (l10n) => l10n.settingsProfileTitle, const SignatureSection()),
          _settingsSectionRoute('language', (l10n) => l10n.settingsLanguageTitle, const LanguageSection()),
          _settingsSectionRoute('publishing', (l10n) => l10n.settingsPublishingTitle, const PublishingSection()),
          _settingsSectionRoute('image-hosts', (l10n) => l10n.settingsImageHostsTitle, const ImageHostsSection()),
          _settingsSectionRoute('trust', (l10n) => l10n.trustSettingsTitle, const TrustSection()),
          _settingsSectionRoute('storage', (l10n) => l10n.settingsStorageTitle, const StorageSection()),
          _settingsSectionRoute('own-contents', (l10n) => l10n.settingsOwnContentsTitle, const OwnContentsSection()),
          _settingsSectionRoute(
            'exchange-stats',
            (l10n) => l10n.settingsExchangeStatsTitle,
            const ExchangeStatsSection(),
          ),
          _settingsSectionRoute('debug', (l10n) => l10n.settingsDebugTitle, const DebugSection()),
          GoRoute(path: 'exchange-logs', pageBuilder: (context, state) => _fadePage(const ExchangeLogsScreen())),
        ],
      ),
      GoRoute(path: avatarPickerPath, pageBuilder: (context, state) => _fadePage(const AvatarPickerScreen())),
      GoRoute(
        path: selectOptionsPath,
        pageBuilder: (context, state) => _fadePage(SelectOptionsScreen(params: state.extra! as SelectOptionsParams)),
      ),
      GoRoute(
        path: tagPickerPath,
        pageBuilder: (context, state) => _fadePage(TagPickerScreen(selectedTags: state.extra! as List<Tag>)),
      ),
      GoRoute(
        path: reactionPickerPath,
        pageBuilder: (context, state) {
          return _fadePage(AvatarPickerScreen(title: context.loc.reactionPickerTitle));
        },
      ),
      GoRoute(
        path: searchPath,
        pageBuilder: (context, state) => _fadePage(const SearchScreen()),
        routes: [
          GoRoute(
            path: 'results',
            pageBuilder: (context, state) => _fadePage(_searchResultsScreenFor(state.uri.queryParameters)),
          ),
        ],
      ),
      GoRoute(
        path: signaturePath,
        pageBuilder: (context, state) => _fadePage(SignatureScreen(signatureId: state.pathParameters['id']!)),
      ),
      GoRoute(
        path: mediaViewerPath,
        pageBuilder: (context, state) => _fadePage(MediaViewerScreen(params: state.extra! as MediaViewerParams)),
      ),
      GoRoute(
        path: drawingEditorPath,
        pageBuilder: (context, state) {
          return _fadePage(DrawingEditorScreen(initialDrawing: state.extra as Drawing? ?? const Drawing.empty()));
        },
      ),
      GoRoute(path: drawingFormatPath, pageBuilder: (context, state) => _fadePage(const DrawingFormatScreen())),
      GoRoute(
        path: drawingViewerPath,
        pageBuilder: (context, state) => _fadePage(DrawingViewerScreen(params: state.extra! as DrawingViewerParams)),
      ),
      GoRoute(
        path: contentDetailPath,
        pageBuilder: (context, state) => _fadePage(_contentDetailScreenFor(state.extra! as Content)),
      ),
    ],
  );
});

/// Notifier interne qui ne fait rien pour l'instant.
class _RouterRefreshNotifier extends ChangeNotifier {
  /// Crée un [_RouterRefreshNotifier] qui n'écoute rien pour l'instant.
  _RouterRefreshNotifier(Ref ref);
}

/// Retourne la page de résultats correspondant aux paramètres de requête [queryParameters].
///
/// Le flair est prioritaire sur la recherche globale : sa présence signifie
/// que l'utilisateur a choisi une suggestion précise.
Widget _searchResultsScreenFor(Map<String, String> queryParameters) {
  final flair = queryParameters[searchFlairParam];
  if (flair != null) {
    return SearchResultsScreen(criteria: FlairSearchCriteria(flair));
  }
  final query = queryParameters[searchQueryParam];
  if (query != null) {
    return SearchResultsScreen(criteria: QuerySearchCriteria(query));
  }
  return const ErrorRoutePage(message: 'Missing search criteria');
}

/// Retourne la page de détail adaptée au type concret de [content].
Widget _contentDetailScreenFor(Content content) {
  if (content is TextContent) return TextContentDetailScreen(content: content);
  if (content is LinkContent) return LinkContentDetailScreen(content: content);
  if (content is MediaContent) return MediaContentDetailScreen(content: content);
  if (content is DrawingContent) return DrawingContentDetailScreen(content: content);
  return const ErrorRoutePage(message: 'Unknown content type');
}
