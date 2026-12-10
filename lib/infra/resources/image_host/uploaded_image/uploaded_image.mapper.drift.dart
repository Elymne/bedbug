import 'package:bedbug/infra/resources/data.exception.dart';
import 'package:bedbug/infra/resources/drift.database.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';
import 'package:drift/drift.dart';

/// Conversion entre un [UploadedImage] et sa ligne de la table `uploaded_images`.
abstract final class UploadedImageDriftMapper {
  /// Reconstruit l'envoi de la ligne.
  ///
  /// Lève une [DataException] si la ligne ne peut pas être convertie, notamment si son hébergeur est inconnu.
  ///
  /// - [row] : ligne lue dans la table `uploaded_images`.
  static UploadedImage toEntity(UploadedImageRow row) {
    try {
      return UploadedImage(
        id: row.id,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
        kind: ImageHostKind.values.firstWhere((kind) => kind.value == row.kind),
        url: row.url,
        deleteHandle: row.deleteHandle,
        contentId: row.contentId,
      );
    } catch (error) {
      throw DataException('UploadedImageDriftMapper', error);
    }
  }

  /// Construit la ligne à écrire pour un envoi.
  ///
  /// - [entity] : envoi à écrire.
  static UploadedImagesCompanion toCompanion(UploadedImage entity) {
    return UploadedImagesCompanion.insert(
      id: entity.id,
      createdAt: entity.createdAt,
      updatedAt: entity.updatedAt,
      kind: entity.kind.value,
      url: entity.url,
      deleteHandle: entity.deleteHandle,
      contentId: Value(entity.contentId),
    );
  }
}
