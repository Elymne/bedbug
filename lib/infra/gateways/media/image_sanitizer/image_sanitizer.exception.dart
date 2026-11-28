/// Exception levée lorsqu'une photo ne peut pas être nettoyée : format illisible, fichier abîmé, erreur native.
///
/// Levée dans les gateways de nettoyage de photo. Une photo qui ne peut pas être nettoyée n'est jamais diffusée.
class ImageSanitizerException implements Exception {
  /// Crée une [ImageSanitizerException].
  ///
  /// - [source] : nom du gateway où l'erreur s'est produite.
  /// - [cause] : erreur originale ayant déclenché l'exception.
  const ImageSanitizerException(this.source, this.cause);

  /// Nom du gateway où l'erreur s'est produite.
  final String source;

  /// Erreur originale ayant déclenché l'exception.
  final Object cause;

  @override
  String toString() {
    return 'ImageSanitizerException[$source]: $cause';
  }
}
