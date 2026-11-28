import 'package:bedbug/infra/resources/drift.database.dart';
import 'package:bedbug/infra/resources/drift.guard.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.mapper.drift.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Nom du repository, repris dans ses exceptions.
const String _source = 'DriftUploadedImageRepository';

/// Provider du [DriftUploadedImageRepository].
final uploadedImageRepositoryProvider = Provider<UploadedImageRepository>((ref) {
  return DriftUploadedImageRepository(ref.read(appDatabaseProvider));
});

/// Implémentation de [UploadedImageRepository] sur la table `uploaded_images`, sans clé étrangère vers les contenus
/// pour que l'envoi survive à la suppression de son contenu.
class DriftUploadedImageRepository implements UploadedImageRepository {
  /// Crée un [DriftUploadedImageRepository].
  ///
  /// - [_database] : base SQLite de l'app.
  DriftUploadedImageRepository(this._database);

  /// Base SQLite de l'app.
  final AppDatabase _database;

  @override
  Future<void> save(UploadedImage image) {
    return guardDrift(_source, () async {
      await _database.into(_database.uploadedImages).insert(UploadedImageDriftMapper.toCompanion(image));
    });
  }

  @override
  Future<UploadedImage?> getById(String id) {
    return guardDrift(_source, () async {
      final query = _database.select(_database.uploadedImages)..where((table) => table.id.equals(id));
      final row = await query.getSingleOrNull();
      if (row == null) {
        return null;
      }
      return UploadedImageDriftMapper.toEntity(row);
    });
  }

  @override
  Future<void> attachToContent(List<String> ids, String contentId, DateTime attachedAt) {
    return guardDrift(_source, () async {
      if (ids.isEmpty) {
        return;
      }
      final statement = _database.update(_database.uploadedImages)..where((table) => table.id.isIn(ids));
      await statement.write(UploadedImagesCompanion(contentId: Value(contentId), updatedAt: Value(attachedAt)));
    });
  }

  /// Une jointure à gauche sur les contenus : un envoi rattaché dont le contenu ne répond plus est orphelin. Les plus
  /// anciens d'abord : ce sont ceux qui attendent depuis le plus longtemps.
  @override
  Future<List<UploadedImage>> getOrphans(DateTime unpublishedBefore) {
    return guardDrift(_source, () async {
      final uploadedImages = _database.uploadedImages;
      final contents = _database.contents;
      final query =
          _database.select(uploadedImages).join([
            leftOuterJoin(contents, contents.id.equalsExp(uploadedImages.contentId), useColumns: false),
          ])..where(
            (uploadedImages.contentId.isNotNull() & contents.id.isNull()) |
                (uploadedImages.contentId.isNull() &
                    uploadedImages.createdAt.isSmallerThanValue(unpublishedBefore.millisecondsSinceEpoch)),
          );
      query.orderBy([OrderingTerm.asc(uploadedImages.createdAt)]);
      final rows = await query.get();
      return [for (final row in rows) UploadedImageDriftMapper.toEntity(row.readTable(uploadedImages))];
    });
  }

  @override
  Future<void> deleteMany(List<String> ids) {
    return guardDrift(_source, () async {
      if (ids.isEmpty) {
        return;
      }
      final statement = _database.delete(_database.uploadedImages)..where((table) => table.id.isIn(ids));
      await statement.go();
    });
  }
}
