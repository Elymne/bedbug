/// Contrat du repository gérant la marque d'installation de l'app.
///
/// La marque est posée dans les données de l'app, qui disparaissent quand l'app est désinstallée. Son absence révèle
/// une installation neuve, ou des données effacées : ce qui est gardé ailleurs, et survit à une désinstallation (le
/// Keychain iOS), peut alors être oublié pour que l'app reparte de zéro sur les deux systèmes.
abstract class InstallMarkerRepository {
  /// Indique si la marque a déjà été posée sur cette installation.
  Future<bool> isMarked();

  /// Pose la marque sur cette installation.
  Future<void> mark();
}
