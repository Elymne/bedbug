import 'package:bedbug/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.usecase.dart';

/// Échecs possibles du [DisconnectImageHostUsecase].
enum DisconnectImageHostFailure {
  /// Le compte n'a pas pu être retiré du stockage chiffré.
  storageError,

  /// Erreur inattendue lors de la déconnexion.
  unknown,
}
