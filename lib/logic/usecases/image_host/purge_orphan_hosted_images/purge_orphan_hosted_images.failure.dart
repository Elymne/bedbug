import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.usecase.dart';

/// Échecs possibles du [PurgeOrphanHostedImagesUsecase].
enum PurgeOrphanHostedImagesFailure {
  /// Un envoi gardé est illisible.
  invalidData,

  /// Erreur de la base locale.
  storageError,

  /// Erreur inattendue lors de la purge.
  unknown,
}
