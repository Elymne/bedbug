import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.usecase.dart';

/// Échecs possibles du [ConnectImageHostUsecase].
enum ConnectImageHostFailure {
  /// Ce build ne peut pas se connecter à l'hébergeur : son identifiant d'app manque.
  unavailable,

  /// L'utilisateur a fermé la page de connexion sans aller au bout. Rien à signaler.
  cancelled,

  /// L'hébergeur est injoignable.
  network,

  /// L'hébergeur refuse temporairement la connexion : quota dépassé.
  rateLimited,

  /// L'hébergeur a refusé la connexion ou rendu une réponse illisible.
  hostError,

  /// Le compte n'a pas pu être gardé dans le stockage chiffré.
  storageError,

  /// Erreur inattendue lors de la connexion.
  unknown,
}
