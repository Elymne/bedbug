import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.service.dart';

/// Échecs possibles du [GetUsableImageHostAccountService].
enum GetUsableImageHostAccountFailure {
  /// Ce build ne peut pas joindre l'hébergeur : son identifiant d'app manque.
  unavailable,

  /// L'utilisateur n'a associé aucun compte à cet hébergeur.
  notConnected,

  /// Le compte a expiré, ou l'hébergeur refuse ses jetons : l'utilisateur doit se reconnecter.
  reconnectionRequired,

  /// L'hébergeur est injoignable : le jeton n'a pas pu être renouvelé.
  network,

  /// L'hébergeur refuse temporairement le renouvellement : quota dépassé.
  rateLimited,

  /// L'hébergeur a rendu une réponse illisible ou une erreur inattendue au renouvellement.
  hostError,

  /// Le compte gardé est illisible.
  invalidData,

  /// Le stockage chiffré des comptes n'a pas pu être lu ou écrit.
  storageError,

  /// Erreur inattendue.
  unknown,
}
