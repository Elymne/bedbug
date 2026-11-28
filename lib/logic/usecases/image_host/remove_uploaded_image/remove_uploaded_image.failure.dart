import 'package:bedbug/logic/usecases/image_host/remove_uploaded_image/remove_uploaded_image.usecase.dart';

/// Échecs possibles du [RemoveUploadedImageUsecase].
enum RemoveUploadedImageFailure {
  /// L'image appartient déjà à un contenu publié : elle part avec la suppression du contenu, pas depuis le formulaire.
  alreadyPublished,

  /// Un envoi gardé est illisible.
  invalidData,

  /// Erreur de la base locale.
  storageError,

  /// Erreur inattendue lors du retrait.
  unknown,
}
