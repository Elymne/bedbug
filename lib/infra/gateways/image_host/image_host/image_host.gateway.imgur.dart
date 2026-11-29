import 'dart:math';

import 'package:bedbug/core/config/http_config.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.config.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.exception.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.gateway.dart';
import 'package:bedbug/infra/resources/content/content/media_file_format.enum.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

/// Page de connexion OAuth 2 d'Imgur.
const String _authorizeUrl = 'https://api.imgur.com/oauth2/authorize';

/// Point d'envoi et de suppression des images de l'API Imgur.
const String _imageEndpoint = 'https://api.imgur.com/3/image';

/// Point de l'API Imgur qui décrit le compte du jeton envoyé : sert à vérifier que le jeton est encore accepté.
const String _accountEndpoint = 'https://api.imgur.com/3/account/me';

/// Code d'erreur renvoyé par `flutter_web_auth_2` quand l'utilisateur ferme la page de connexion.
const String _cancelledCode = 'CANCELED';

/// Provider du [ImgurImageHostGateway].
final imgurImageHostGatewayProvider = Provider<ImgurImageHostGateway>((ref) => ImgurImageHostGateway());

/// Implémentation de [ImageHostGateway] pour Imgur : connexion OAuth 2 dans le navigateur, puis l'API v3 avec Dio.
///
/// La connexion utilise le flux « implicite » d'OAuth 2 : Imgur renvoie directement le jeton dans l'adresse de retour,
/// sans échange de code. Ce flux est le seul qui n'exige pas le client secret de l'app : sans serveur, ce secret
/// finirait dans l'APK, où n'importe qui pourrait le lire.
class ImgurImageHostGateway implements ImageHostGateway {
  /// Crée un [ImgurImageHostGateway].
  ImgurImageHostGateway();

  /// Client HTTP de l'API Imgur. Un envoi d'image peut être long sur un réseau mobile : le délai d'envoi est large.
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
    return ImageHostKind.imgur;
  }

  @override
  bool isAvailable() {
    return imgurClientId.isNotEmpty;
  }

  @override
  Future<ImageHostAccount> connect() async {
    final state = _randomState();
    final authorizeUri = Uri.parse(_authorizeUrl)
        .replace(queryParameters: {'client_id': imgurClientId, 'response_type': 'token', 'state': state});

    final String callback;
    try {
      callback = await FlutterWebAuth2.authenticate(
        url: authorizeUri.toString(),
        callbackUrlScheme: imageHostCallbackScheme,
      );
    } on PlatformException catch (error) {
      if (error.code == _cancelledCode) {
        throw ImageHostException('ImgurImageHostGateway', error, reason: ImageHostErrorReason.cancelled);
      }
      throw ImageHostException('ImgurImageHostGateway', error);
    }

    // Imgur place le jeton dans le fragment (`#access_token=…`) : il n'est ainsi jamais envoyé à un serveur.
    final parameters = Uri.splitQueryString(Uri.parse(callback).fragment);
    if (parameters['state'] != state) {
      throw const ImageHostException('ImgurImageHostGateway', 'state mismatch', reason: ImageHostErrorReason.rejected);
    }
    final accessToken = parameters['access_token'];
    final accountId = parameters['account_id'];
    final username = parameters['account_username'];
    final expiresIn = int.tryParse(parameters['expires_in'] ?? '');
    if (accessToken == null || accountId == null || username == null || expiresIn == null) {
      throw ImageHostException('ImgurImageHostGateway', 'incomplete callback: ${parameters.keys}');
    }

    final lifetime = Duration(seconds: expiresIn);
    return ImageHostAccount(
      kind: kind,
      accountId: accountId,
      username: username,
      accessToken: accessToken,
      expiresAt: DateTime.now().add(lifetime < imageHostAccountMaxLifetime ? lifetime : imageHostAccountMaxLifetime),
    );
  }

  @override
  Uri signUpUrl() {
    return Uri.parse('https://imgur.com/register');
  }

  @override
  Uri accountUrl(ImageHostAccount account) {
    return Uri.https('imgur.com', '/user/${Uri.encodeComponent(account.username)}/posts');
  }

  @override
  Future<void> verify(ImageHostAccount account) async {
    try {
      await _dio.get<void>(
        _accountEndpoint,
        options: Options(headers: {'Authorization': 'Bearer ${account.accessToken}'}),
      );
    } on DioException catch (error) {
      throw ImageHostException('ImgurImageHostGateway', _describe(error), reason: _reasonOf(error));
    }
  }

  @override
  Future<HostedImage> upload(ImageHostAccount account, Uint8List bytes, MediaFileFormat format) async {
    final form = FormData.fromMap({
      'type': 'file',
      'image': MultipartFile.fromBytes(bytes, filename: 'bedbug.${format.extension}'),
    });
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _imageEndpoint,
        data: form,
        options: Options(headers: {'Authorization': 'Bearer ${account.accessToken}'}),
      );
      final data = response.data?['data'];
      if (data is! Map<String, dynamic> || data['link'] is! String || data['deletehash'] is! String) {
        throw const ImageHostException('ImgurImageHostGateway', 'unreadable upload response');
      }
      return HostedImage(url: data['link'] as String, deleteHandle: data['deletehash'] as String);
    } on DioException catch (error) {
      throw ImageHostException('ImgurImageHostGateway', _describe(error), reason: _reasonOf(error));
    }
  }

  @override
  Future<void> delete(String deleteHandle) async {
    try {
      await _dio.delete<void>(
        '$_imageEndpoint/${Uri.encodeComponent(deleteHandle)}',
        options: Options(headers: {'Authorization': 'Client-ID $imgurClientId'}),
      );
    } on DioException catch (error) {
      // Une image déjà absente chez Imgur est le résultat attendu : la suppression est faite.
      if (error.response?.statusCode == 404) {
        return;
      }
      throw ImageHostException('ImgurImageHostGateway', _describe(error), reason: _reasonOf(error));
    }
  }

  /// Retourne une valeur aléatoire imprévisible pour le paramètre `state` d'OAuth.
  ///
  /// Imgur la renvoie telle quelle dans l'adresse de retour : une valeur différente signale une réponse qui ne
  /// correspond pas à la connexion lancée par l'app, et qui est refusée.
  String _randomState() {
    final random = Random.secure();
    return List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
  }

  /// Classe l'erreur Dio [error] dans une catégorie commune à tous les hébergeurs.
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
    if (statusCode == 429) {
      return ImageHostErrorReason.rateLimited;
    }
    if (statusCode == 400 || statusCode == 413 || statusCode == 415) {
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
