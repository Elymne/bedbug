import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.usecase.dart';

/// Échecs possibles du [GetImageHostsUsecase].
enum GetImageHostsFailure {
  /// Un compte gardé est illisible.
  invalidData,

  /// Erreur du stockage chiffré.
  storageError,

  /// Erreur inattendue lors de la lecture des hébergeurs.
  unknown,
}
