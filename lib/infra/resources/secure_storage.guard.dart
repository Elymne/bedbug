import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/datasource.exception.dart';

/// Exécute une opération sur le stockage chiffré et traduit ses échecs en exceptions de la couche resources.
///
/// Le stockage chiffré (Keystore Android, Keychain iOS) échoue par des `PlatformException` natives : les use cases ne
/// doivent connaître que [DatasourceException]. Les [DataException] levées par les mappers, et les
/// [DatasourceException] déjà levées par le repository, passent telles quelles. Équivalent de `guardDrift` pour les
/// repositories qui gardent des secrets hors de la base.
///
/// - [source] : nom du repository, repris dans l'exception.
/// - [action] : opération à exécuter sur le stockage chiffré.
Future<T> guardSecureStorage<T>(String source, Future<T> Function() action) async {
  try {
    return await action();
  } on DataException {
    rethrow;
  } on DatasourceException {
    rethrow;
  } on Exception catch (error) {
    throw DatasourceException(source, error);
  }
}
