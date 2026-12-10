import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.mapper.secure_storage.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.repository.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/secure_storage.guard.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Préfixe des clés des comptes dans le stockage chiffré, suivi de la valeur de leur [ImageHostKind].
const String _keyPrefix = 'image_host_account.';

/// Provider du [SecureStorageImageHostAccountRepository].
///
/// iOS : le jeton n'est lisible qu'une fois le téléphone déverrouillé après son démarrage, et reste sur cet appareil
/// (`this_device`) : il n'est ni synchronisé par iCloud ni restauré sur un autre téléphone. Android : la clé de
/// chiffrement vit dans le Keystore, et le fichier chiffré est exclu des sauvegardes (`backup_rules.xml`,
/// `data_extraction_rules.xml`).
final imageHostAccountRepositoryProvider = Provider<ImageHostAccountRepository>((ref) {
  return SecureStorageImageHostAccountRepository(
    const FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device)),
  );
});

/// Implémentation de [ImageHostAccountRepository] gardant chaque compte chiffré par le système, via
/// `flutter_secure_storage` : Keystore sur Android, Keychain sur iOS.
///
/// La clé de chiffrement est créée et gardée par le système, sans jamais sortir de l'appareil : aucun serveur n'est
/// nécessaire, et l'app elle-même ne la voit pas.
class SecureStorageImageHostAccountRepository implements ImageHostAccountRepository {
  /// Crée un [SecureStorageImageHostAccountRepository].
  ///
  /// - [_storage] : stockage chiffré du système.
  SecureStorageImageHostAccountRepository(this._storage);

  /// Stockage chiffré du système.
  final FlutterSecureStorage _storage;

  @override
  Future<List<ImageHostAccount>> getAll() async {
    return guardSecureStorage('SecureStorageImageHostAccountRepository', () async {
      final values = await _storage.readAll();
      return [
        for (final kind in ImageHostKind.values)
          if (values[_keyOf(kind)] case final value?) ImageHostAccountSecureStorageMapper.toEntity(value),
      ];
    });
  }

  @override
  Future<ImageHostAccount?> get(ImageHostKind kind) async {
    return guardSecureStorage('SecureStorageImageHostAccountRepository', () async {
      final value = await _storage.read(key: _keyOf(kind));
      if (value == null) {
        return null;
      }
      return ImageHostAccountSecureStorageMapper.toEntity(value);
    });
  }

  @override
  Future<void> save(ImageHostAccount account) async {
    return guardSecureStorage('SecureStorageImageHostAccountRepository', () async {
      await _storage.write(key: _keyOf(account.kind), value: ImageHostAccountSecureStorageMapper.toValue(account));
    });
  }

  @override
  Future<void> delete(ImageHostKind kind) async {
    return guardSecureStorage('SecureStorageImageHostAccountRepository', () async {
      await _storage.delete(key: _keyOf(kind));
    });
  }

  /// Supprime la clé de chaque hébergeur une à une, plutôt que de vider tout le stockage chiffré, qui peut garder
  /// d'autres secrets que les comptes.
  @override
  Future<void> deleteAll() async {
    return guardSecureStorage('SecureStorageImageHostAccountRepository', () async {
      for (final kind in ImageHostKind.values) {
        await _storage.delete(key: _keyOf(kind));
      }
    });
  }

  /// Retourne la clé du compte de l'hébergeur [kind], construite sur sa valeur persistée plutôt que son nom, pour
  /// survivre à un renommage.
  ///
  /// - [kind] : hébergeur du compte.
  String _keyOf(ImageHostKind kind) {
    return '$_keyPrefix${kind.value}';
  }
}
