/// Exception levée lorsque la galerie du téléphone ne peut pas fournir la photo choisie.
///
/// Levée dans les gateways de sélection de photo. [isAccessDenied] distingue un refus d'accès de l'utilisateur, qu'on
/// lui explique, d'une autre erreur (fichier illisible, erreur native).
class PhotoPickerException implements Exception {
  /// Crée une [PhotoPickerException].
  ///
  /// - [source] : nom du gateway où l'erreur s'est produite.
  /// - [cause] : erreur originale ayant déclenché l'exception.
  /// - [isAccessDenied] : `true` si l'utilisateur a refusé l'accès à sa galerie.
  const PhotoPickerException(this.source, this.cause, {this.isAccessDenied = false});

  /// Nom du gateway où l'erreur s'est produite.
  final String source;

  /// Erreur originale ayant déclenché l'exception.
  final Object cause;

  /// Indique si l'utilisateur a refusé l'accès à sa galerie.
  final bool isAccessDenied;

  @override
  String toString() {
    return 'PhotoPickerException[$source]: $cause';
  }
}
