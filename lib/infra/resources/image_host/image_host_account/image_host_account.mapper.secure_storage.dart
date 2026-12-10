import 'dart:convert';

import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';

/// Conversion entre un [ImageHostAccount] et la valeur JSON qui le représente dans le stockage chiffré.
///
/// Le stockage chiffré ne garde que des chaînes : un compte y est écrit en entier, sous une seule clé.
abstract final class ImageHostAccountSecureStorageMapper {
  /// Reconstruit le compte de la valeur [value].
  ///
  /// Lève une [DataException] si la valeur ne peut pas être convertie (JSON illisible, champ manquant, hébergeur
  /// inconnu).
  ///
  /// - [value] : valeur JSON lue dans le stockage chiffré.
  static ImageHostAccount toEntity(String value) {
    try {
      final json = jsonDecode(value) as Map<String, dynamic>;
      final kindValue = json['kind'] as int;
      return ImageHostAccount(
        kind: ImageHostKind.values.firstWhere((kind) => kind.value == kindValue),
        accountId: json['accountId'] as String,
        username: json['username'] as String,
        accessToken: json['accessToken'] as String,
        accessTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(json['accessTokenExpiresAt'] as int),
        refreshToken: json['refreshToken'] as String,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(json['expiresAt'] as int),
      );
    } catch (error) {
      throw DataException('ImageHostAccountSecureStorageMapper', error);
    }
  }

  /// Construit la valeur JSON à écrire pour [entity].
  ///
  /// - [entity] : compte à écrire.
  static String toValue(ImageHostAccount entity) {
    return jsonEncode({
      'kind': entity.kind.value,
      'accountId': entity.accountId,
      'username': entity.username,
      'accessToken': entity.accessToken,
      'accessTokenExpiresAt': entity.accessTokenExpiresAt.millisecondsSinceEpoch,
      'refreshToken': entity.refreshToken,
      'expiresAt': entity.expiresAt.millisecondsSinceEpoch,
    });
  }
}
