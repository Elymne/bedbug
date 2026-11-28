import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/logic/usecases/image_host/remove_uploaded_image/remove_uploaded_image.usecase.dart';

/// Paramètres du [RemoveUploadedImageUsecase].
class RemoveUploadedImageParams extends Params {
  /// Crée des [RemoveUploadedImageParams].
  ///
  /// - [uploadedImageId] : identifiant de l'envoi retiré du formulaire.
  const RemoveUploadedImageParams({required this.uploadedImageId});

  /// Identifiant de l'envoi retiré du formulaire.
  final String uploadedImageId;
}
