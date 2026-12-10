/// Exception levée lorsqu'un hébergeur d'images refuse ou ne peut pas traiter une demande.
///
/// Levée dans les gateways d'hébergeur d'images. [reason] permet aux use cases de réagir sans connaître l'hébergeur :
/// redemander la connexion, réessayer plus tard, ou ne rien faire quand l'utilisateur a lui-même annulé.
class ImageHostException implements Exception {
  /// Crée une [ImageHostException].
  ///
  /// - [source] : nom du gateway où l'erreur s'est produite.
  /// - [cause] : erreur originale ayant déclenché l'exception.
  /// - [reason] : catégorie de l'erreur, commune à tous les hébergeurs. Par défaut : [ImageHostErrorReason.unknown].
  const ImageHostException(this.source, this.cause, {this.reason = ImageHostErrorReason.unknown});

  /// Nom du gateway où l'erreur s'est produite.
  final String source;

  /// Erreur originale ayant déclenché l'exception.
  final Object cause;

  /// Catégorie de l'erreur, commune à tous les hébergeurs.
  final ImageHostErrorReason reason;

  @override
  String toString() {
    return 'ImageHostException[$source, ${reason.name}]: $cause';
  }
}

/// Catégorie d'une [ImageHostException], commune à tous les hébergeurs.
enum ImageHostErrorReason {
  /// L'utilisateur a fermé la page de connexion de l'hébergeur sans aller au bout.
  cancelled,

  /// L'hébergeur refuse le jeton : expiré ou retiré par l'utilisateur. Il faut se reconnecter.
  unauthorized,

  /// L'hébergeur refuse temporairement la demande : quota dépassé.
  rateLimited,

  /// L'hébergeur est injoignable : pas de réseau, délai dépassé.
  network,

  /// L'hébergeur refuse l'image elle-même : format, poids ou contenu non accepté.
  rejected,

  /// Toute autre erreur, y compris une réponse illisible de l'hébergeur.
  unknown,
}
