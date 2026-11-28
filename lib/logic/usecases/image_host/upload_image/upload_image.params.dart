import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.usecase.dart';

/// Paramètres du [UploadImageUsecase].
class UploadImageParams extends Params {
  /// Crée des [UploadImageParams].
  ///
  /// - [kind] : hébergeur chez qui envoyer la photo, depuis le compte que l'utilisateur y a associé.
  const UploadImageParams({required this.kind});

  /// Hébergeur chez qui envoyer la photo, depuis le compte que l'utilisateur y a associé.
  final ImageHostKind kind;
}
