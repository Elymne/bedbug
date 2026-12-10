import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.usecase.dart';

/// Échecs possibles du [UploadImageUsecase].
enum UploadImageFailure {
  /// Ce build ne peut pas envoyer chez cet hébergeur : son identifiant d'app manque.
  unavailable,

  /// L'utilisateur n'a associé aucun compte à cet hébergeur : il doit d'abord se connecter.
  notConnected,

  /// Le jeton du compte a expiré ou a été retiré chez l'hébergeur : il faut se reconnecter.
  reconnectionRequired,

  /// L'utilisateur a fermé la galerie sans choisir de photo. Rien à signaler.
  cancelled,

  /// L'utilisateur a refusé l'accès à sa galerie.
  accessDenied,

  /// Le fichier choisi n'est pas une photo lisible : il n'est jamais envoyé.
  unreadableImage,

  /// L'hébergeur est injoignable.
  network,

  /// L'hébergeur refuse temporairement l'envoi : quota dépassé.
  rateLimited,

  /// L'hébergeur refuse la photo elle-même : format, poids ou contenu non accepté.
  rejected,

  /// L'hébergeur a rendu une réponse illisible ou une erreur inattendue.
  hostError,

  /// L'envoi n'a pas pu être gardé sur l'appareil : la photo a été retirée de chez l'hébergeur.
  storageError,

  /// Erreur inattendue lors de l'envoi.
  unknown,
}
