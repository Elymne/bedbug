import 'package:bedbug/infra/resources/datasource.exception.dart';
import 'package:bedbug/infra/resources/settings/install_marker/install_marker.repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clé de la marque d'installation dans les préférences.
const String _markerKey = 'install_marker';

/// Provider du [SharedPreferencesInstallMarkerRepository].
final installMarkerRepositoryProvider = Provider<InstallMarkerRepository>((ref) {
  return SharedPreferencesInstallMarkerRepository();
});

/// Implémentation de [InstallMarkerRepository] posant la marque dans les préférences de l'app.
///
/// Les préférences sont effacées à la désinstallation, sur Android comme sur iOS.
class SharedPreferencesInstallMarkerRepository implements InstallMarkerRepository {
  /// Crée un [SharedPreferencesInstallMarkerRepository].
  SharedPreferencesInstallMarkerRepository();

  @override
  Future<bool> isMarked() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return preferences.getBool(_markerKey) ?? false;
    } on Exception catch (error) {
      throw DatasourceException('SharedPreferencesInstallMarkerRepository', error);
    }
  }

  @override
  Future<void> mark() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_markerKey, true);
    } on Exception catch (error) {
      throw DatasourceException('SharedPreferencesInstallMarkerRepository', error);
    }
  }
}
