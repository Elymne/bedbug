import 'dart:convert';
import 'dart:math';

import 'package:bedbug/core/config/http_config.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.config.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.gateway.dart';
import 'package:bedbug/infra/resources/content/content/media_file_format.enum.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

/// Page de connexion OAuth 2 de Dropbox.
const String _authorizeUrl = 'https://www.dropbox.com/oauth2/authorize';

/// Point d'échange du code de connexion, et de renouvellement du jeton d'accès.
const String _tokenEndpoint = 'https://api.dropboxapi.com/oauth2/token';

/// Point de l'API Dropbox qui décrit le compte du jeton envoyé : donne le nom du compte, et sert à vérifier que le
/// jeton est encore accepté.
const String _accountEndpoint = 'https://api.dropboxapi.com/2/users/get_current_account';

/// Point d'envoi des fichiers de l'API Dropbox, sur le domaine réservé aux contenus.
const String _uploadEndpoint = 'https://content.dropboxapi.com/2/files/upload';

/// Point de création du lien public d'un fichier.
const String _sharedLinkEndpoint = 'https://api.dropboxapi.com/2/sharing/create_shared_link_with_settings';

/// Point de suppression d'un fichier.
const String _deleteEndpoint = 'https://api.dropboxapi.com/2/files/delete_v2';

/// Domaine qui sert directement le contenu d'un lien partagé, sans la page d'aperçu de Dropbox.
const String _directLinkHost = 'dl.dropboxusercontent.com';

/// Domaines des liens partagés rendus par Dropbox, convertis en liens directs.
const Set<String> _sharedLinkHosts = {'www.dropbox.com', 'dropbox.com'};

/// Code d'erreur renvoyé par `flutter_web_auth_2` quand l'utilisateur ferme la page de connexion.
const String _cancelledCode = 'CANCELED';

/// Caractères autorisés dans le vérificateur PKCE (RFC 7636).
const String _verifierAlphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

/// Provider du [DropboxImageHostGateway].
final dropboxImageHostGatewayProvider = Provider<DropboxImageHostGateway>((ref) => DropboxImageHostGateway());

/// Implémentation de [ImageHostGateway] pour Dropbox : connexion OAuth 2 dans le navigateur, puis l'API v2 avec Dio.
///
/// La connexion utilise le flux « code » d'OAuth 2 avec PKCE : l'app prouve qu'elle a lancé la connexion avec un
/// secret à usage unique, créé pour l'occasion, au lieu du client secret de l'app. Sans serveur, ce client secret
/// finirait dans l'APK, où n'importe qui pourrait le lire. Les photos vont dans le dossier réservé à l'app sur le
/// Dropbox de l'utilisateur, la seule partie de son Dropbox que l'app peut voir.
class DropboxImageHostGateway implements ImageHostGateway {
  /// Crée un [DropboxImageHostGateway].
  DropboxImageHostGateway();

  /// Client HTTP de l'API Dropbox. Un envoi d'image peut être long sur un réseau mobile : le délai d'envoi est large.
  final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 60),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'User-Agent': appUserAgent},
    ),
  );

  @override
  ImageHostKind get kind {
    return ImageHostKind.dropbox;
  }

  @override
  bool isAvailable() {
    return _appKey.isNotEmpty;
  }

  @override
  Future<ImageHostAccount> connect() async {
    final state = _randomString(32);
    final verifier = _randomString(64);
    final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final authorizeUri = Uri.parse(_authorizeUrl).replace(
      queryParameters: {
        'client_id': _appKey,
        'response_type': 'code',
        'redirect_uri': dropboxCallbackUrl,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        // Demande un jeton de renouvellement en plus du jeton d'accès, qui ne vit que quelques heures.
        'token_access_type': 'offline',
        'state': state,
      },
    );

    final String callback;
    try {
      callback = await FlutterWebAuth2.authenticate(
        url: authorizeUri.toString(),
        callbackUrlScheme: imageHostCallbackScheme,
      );
    } on PlatformException catch (error) {
      if (error.code == _cancelledCode) {
        throw ImageHostException('DropboxImageHostGateway', error, reason: ImageHostErrorReason.cancelled);
      }
      throw ImageHostException('DropboxImageHostGateway', error);
    }

    final parameters = Uri.parse(callback).queryParameters;
    if (parameters['state'] != state) {
      throw const ImageHostException(
        'DropboxImageHostGateway',
        'state mismatch',
        reason: ImageHostErrorReason.rejected,
      );
    }
    // L'utilisateur a refusé l'accès sur la page de Dropbox : c'est un choix, comme fermer la page.
    if (parameters['error'] == 'access_denied') {
      throw const ImageHostException(
        'DropboxImageHostGateway',
        'access denied',
        reason: ImageHostErrorReason.cancelled,
      );
    }
    final code = parameters['code'];
    if (code == null) {
      throw ImageHostException('DropboxImageHostGateway', 'incomplete callback: ${parameters['error']}');
    }

    final tokens = await _requestTokens({
      'grant_type': 'authorization_code',
      'code': code,
      'code_verifier': verifier,
      'client_id': _appKey,
      'redirect_uri': dropboxCallbackUrl,
    });
    final refreshToken = tokens['refresh_token'];
    final accountId = tokens['account_id'];
    if (refreshToken is! String || accountId is! String) {
      throw const ImageHostException('DropboxImageHostGateway', 'unreadable token response');
    }
    final now = DateTime.now();
    final accessToken = tokens['access_token'] as String;
    final displayName = await _displayName(accessToken);
    return ImageHostAccount(
      kind: kind,
      accountId: accountId,
      username: displayName,
      accessToken: accessToken,
      accessTokenExpiresAt: now.add(Duration(seconds: tokens['expires_in'] as int)),
      refreshToken: refreshToken,
      expiresAt: now.add(imageHostAccountMaxLifetime),
    );
  }

  @override
  Uri signUpUrl() {
    return Uri.parse('https://www.dropbox.com/register');
  }

  /// Ouvre l'accueil du Dropbox de l'utilisateur : le dossier de l'app y est rangé sous « Applications », dont le
  /// nom dépend de la langue du compte.
  @override
  Uri accountUrl(ImageHostAccount account) {
    return Uri.parse('https://www.dropbox.com/home');
  }

  @override
  Future<ImageHostAccount> refresh(ImageHostAccount account) async {
    final tokens = await _requestTokens({
      'grant_type': 'refresh_token',
      'refresh_token': account.refreshToken,
      'client_id': _appKey,
    });
    return account.copyWith(
      accessToken: tokens['access_token'] as String,
      accessTokenExpiresAt: DateTime.now().add(Duration(seconds: tokens['expires_in'] as int)),
    );
  }

  @override
  Future<void> verify(ImageHostAccount account) async {
    await _displayName(account.accessToken);
  }

  /// Envoie la photo dans le dossier de l'app, puis crée son lien public. Si le lien ne peut pas être créé, la photo
  /// est aussitôt supprimée : sans lien, elle ne servirait à rien, et l'app n'en garderait aucune trace.
  @override
  Future<HostedImage> upload(ImageHostAccount account, Uint8List bytes, MediaFileFormat format) async {
    final String fileId;
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _uploadEndpoint,
        data: Stream.value(bytes),
        options: Options(
          contentType: 'application/octet-stream',
          headers: {
            'Authorization': 'Bearer ${account.accessToken}',
            Headers.contentLengthHeader: bytes.length,
            'Dropbox-API-Arg': jsonEncode({
              'path': '/${DateTime.now().millisecondsSinceEpoch}-${_randomString(8)}.${format.extension}',
              'mode': 'add',
              'autorename': true,
              'mute': true,
            }),
          },
        ),
      );
      final id = response.data?['id'];
      if (id is! String) {
        throw const ImageHostException('DropboxImageHostGateway', 'unreadable upload response');
      }
      fileId = id;
    } on DioException catch (error) {
      throw ImageHostException('DropboxImageHostGateway', _describe(error), reason: _reasonOf(error));
    }

    try {
      return HostedImage(url: await _createDirectLink(account, fileId), deleteHandle: fileId);
    } on ImageHostException {
      try {
        await delete(account, fileId);
      } on ImageHostException {
        // La photo reste dans le dossier de l'app ; l'erreur d'origine est la plus utile à remonter.
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(ImageHostAccount account, String deleteHandle) async {
    try {
      await _dio.post<void>(
        _deleteEndpoint,
        data: {'path': deleteHandle},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${account.accessToken}'},
        ),
      );
    } on DioException catch (error) {
      // Une image déjà absente de chez Dropbox est le résultat attendu : la suppression est faite.
      if (error.response?.statusCode == 409 && '${error.response?.data}'.contains('not_found')) {
        return;
      }
      throw ImageHostException('DropboxImageHostGateway', _describe(error), reason: _reasonOf(error));
    }
  }

  /// Demande des jetons à Dropbox avec les paramètres [parameters], et retourne sa réponse.
  ///
  /// Un jeton de renouvellement refusé (`invalid_grant`) veut dire que l'utilisateur a retiré l'accès de l'app : il
  /// est signalé comme `unauthorized`, pour lui proposer de se reconnecter.
  ///
  /// - [parameters] : paramètres du formulaire envoyé, selon qu'il s'agit d'une connexion ou d'un renouvellement.
  Future<Map<String, dynamic>> _requestTokens(Map<String, String> parameters) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _tokenEndpoint,
        data: parameters,
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final data = response.data;
      if (data == null || data['access_token'] is! String || data['expires_in'] is! int) {
        throw const ImageHostException('DropboxImageHostGateway', 'unreadable token response');
      }
      return data;
    } on DioException catch (error) {
      if (error.response?.statusCode == 400 && '${error.response?.data}'.contains('invalid_grant')) {
        throw ImageHostException(
          'DropboxImageHostGateway',
          _describe(error),
          reason: ImageHostErrorReason.unauthorized,
        );
      }
      throw ImageHostException('DropboxImageHostGateway', _describe(error), reason: _reasonOf(error));
    }
  }

  /// Retourne le nom affiché du compte du jeton [accessToken].
  ///
  /// - [accessToken] : jeton d'accès du compte.
  Future<String> _displayName(String accessToken) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _accountEndpoint,
        // Dropbox attend le corps JSON `null` pour un point sans paramètre.
        data: 'null',
        options: Options(contentType: Headers.jsonContentType, headers: {'Authorization': 'Bearer $accessToken'}),
      );
      final name = response.data?['name'];
      if (name is! Map<String, dynamic> || name['display_name'] is! String) {
        throw const ImageHostException('DropboxImageHostGateway', 'unreadable account response');
      }
      return name['display_name'] as String;
    } on DioException catch (error) {
      throw ImageHostException('DropboxImageHostGateway', _describe(error), reason: _reasonOf(error));
    }
  }

  /// Crée le lien public du fichier [fileId], et retourne l'adresse qui sert directement son contenu.
  ///
  /// Le lien rendu par Dropbox ouvre une page d'aperçu, pas l'image : il est converti vers le domaine qui sert le
  /// fichier lui-même, en gardant la clé du lien (`rlkey`) sans laquelle Dropbox le refuse.
  ///
  /// - [account] : compte qui a envoyé le fichier.
  /// - [fileId] : identifiant Dropbox du fichier.
  Future<String> _createDirectLink(ImageHostAccount account, String fileId) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _sharedLinkEndpoint,
        data: {
          'path': fileId,
          'settings': {'requested_visibility': 'public', 'audience': 'public', 'access': 'viewer'},
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${account.accessToken}'},
        ),
      );
      final sharedUrl = Uri.tryParse('${response.data?['url']}');
      if (sharedUrl == null || sharedUrl.scheme != 'https' || !_sharedLinkHosts.contains(sharedUrl.host)) {
        throw const ImageHostException('DropboxImageHostGateway', 'unreadable shared link response');
      }
      final query = Map.of(sharedUrl.queryParameters)..remove('dl');
      return Uri.https(_directLinkHost, sharedUrl.path, query.isEmpty ? null : query).toString();
    } on DioException catch (error) {
      throw ImageHostException('DropboxImageHostGateway', _describe(error), reason: _reasonOf(error));
    }
  }

  /// App key de BedBug chez Dropbox, lue dans le fichier `.env` ; vide quand elle n'y est pas.
  ///
  /// Lue à chaque usage plutôt qu'au démarrage : le fichier est chargé dans `main`, et les tests n'en chargent aucun.
  String get _appKey {
    if (!dotenv.isInitialized) {
      return '';
    }
    return dotenv.maybeGet(dropboxAppKeyVariable) ?? '';
  }

  /// Retourne une chaîne aléatoire imprévisible de [length] caractères, sûre dans une adresse.
  ///
  /// Sert au paramètre `state` d'OAuth, que Dropbox renvoie tel quel (une valeur différente signale une réponse qui
  /// ne correspond pas à la connexion lancée par l'app), au vérificateur PKCE, et aux noms des fichiers envoyés.
  ///
  /// - [length] : nombre de caractères.
  String _randomString(int length) {
    final random = Random.secure();
    return List.generate(length, (_) => _verifierAlphabet[random.nextInt(_verifierAlphabet.length)]).join();
  }

  /// Classe l'erreur Dio [error] dans une catégorie commune à tous les hébergeurs.
  ///
  /// Dropbox répond 409 aux refus propres à une demande (espace plein, fichier refusé), et 503 quand il demande de
  /// ralentir.
  ///
  /// - [error] : erreur renvoyée par Dio.
  ImageHostErrorReason _reasonOf(DioException error) {
    final statusCode = error.response?.statusCode;
    if (statusCode == null) {
      return ImageHostErrorReason.network;
    }
    if (statusCode == 401 || statusCode == 403) {
      return ImageHostErrorReason.unauthorized;
    }
    if (statusCode == 429 || statusCode == 503) {
      return ImageHostErrorReason.rateLimited;
    }
    if (statusCode == 400 || statusCode == 409 || statusCode == 413 || statusCode == 415) {
      return ImageHostErrorReason.rejected;
    }
    return ImageHostErrorReason.unknown;
  }

  /// Décrit l'erreur Dio [error] sans les en-têtes de la requête, qui contiennent le jeton de l'utilisateur.
  ///
  /// - [error] : erreur renvoyée par Dio.
  String _describe(DioException error) {
    return '${error.type.name} ${error.response?.statusCode ?? ''} ${error.response?.data ?? ''}'.trim();
  }
}
