import 'dart:io';

import 'package:bedbug/infra/resources/drift.database.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.repository.drift.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/drift_test_helper.dart';

/// Insère un contenu texte minimal.
///
/// - [database] : base de test.
/// - [id] : identifiant du contenu.
Future<void> _insertContent(AppDatabase database, String id) async {
  final date = DateTime(2026, 11, 27);
  await database
      .into(database.contents)
      .insert(
        ContentsCompanion.insert(
          id: id,
          createdAt: date,
          updatedAt: date,
          storedAt: date,
          signatureId: 'local',
          type: 0,
          origin: 3,
          bounce: 0,
          title: const Value('Titre'),
          searchTitle: 'titre',
          flair: 'test',
          sizeInBytes: 100,
          broadcastScore: 1,
          survivalScore: 1,
          displayScore: 1,
          tagValues: const [],
          mediaUrls: const [],
          mediaKinds: const [],
        ),
      );
}

/// Crée un envoi chez Dropbox.
///
/// - [id] : identifiant de l'envoi.
/// - [uploadedAt] : date de l'envoi.
UploadedImage _image(String id, DateTime uploadedAt) {
  return UploadedImage(
    id: id,
    createdAt: uploadedAt,
    updatedAt: uploadedAt,
    kind: ImageHostKind.dropbox,
    url: 'https://dl.dropboxusercontent.com/$id.png',
    deleteHandle: 'delete-$id',
  );
}

void main() {
  late ProviderContainer container;
  late AppDatabase database;
  late DriftUploadedImageRepository repository;

  final now = DateTime(2026, 11, 27, 12);
  final abandonedBefore = now.subtract(const Duration(hours: 24));

  setUp(() {
    container = createTestContainer();
    database = container.read(appDatabaseProvider);
    repository = DriftUploadedImageRepository(database);
  });

  tearDown(() {
    container.dispose();
  });

  test('relit un envoi enregistré, code de suppression compris', () async {
    final image = _image('image-1', now);
    await repository.save(image);

    expect(await repository.getById('image-1'), image);
  });

  test('un envoi rattaché à un contenu existant n\'est pas orphelin', () async {
    await _insertContent(database, 'content-1');
    await repository.save(_image('image-1', now.subtract(const Duration(days: 3))));
    await repository.attachToContent(['image-1'], 'content-1', now);

    expect(await repository.getOrphans(abandonedBefore), isEmpty);
    expect((await repository.getById('image-1'))?.contentId, 'content-1');
  });

  test('un envoi dont le contenu a été supprimé est orphelin, quelle que soit sa date', () async {
    await _insertContent(database, 'content-1');
    await repository.save(_image('image-1', now));
    await repository.attachToContent(['image-1'], 'content-1', now);

    await (database.delete(database.contents)..where((table) => table.id.equals('content-1'))).go();

    final orphans = await repository.getOrphans(abandonedBefore);
    expect(orphans.map((image) => image.id), ['image-1']);
  });

  test('un envoi jamais publié n\'est orphelin qu\'une fois abandonné', () async {
    await repository.save(_image('recent', now.subtract(const Duration(hours: 1))));
    await repository.save(_image('abandoned', now.subtract(const Duration(hours: 25))));

    final orphans = await repository.getOrphans(abandonedBefore);
    expect(orphans.map((image) => image.id), ['abandoned']);
  });

  test('oublie les envois supprimés chez l\'hébergeur, et eux seuls', () async {
    await repository.save(_image('image-1', now));
    await repository.save(_image('image-2', now));

    await repository.deleteMany(['image-1', 'missing']);

    expect(await repository.getById('image-1'), isNull);
    expect(await repository.getById('image-2'), isNotNull);
  });

  test('la migration vers la version 2 crée la table sur une base de la version 1', () async {
    final directory = await Directory.systemTemp.createTemp('bedbug_migration');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/app.sqlite');

    // Base de la version 1 : le schéma actuel, sans la table ajoutée en version 2.
    final oldDatabase = AppDatabase(NativeDatabase(file, setup: configureSqlite));
    await oldDatabase.customStatement('DROP TABLE uploaded_images');
    await oldDatabase.customStatement('PRAGMA user_version = 1');
    await oldDatabase.close();

    final migrated = AppDatabase(NativeDatabase(file, setup: configureSqlite));
    addTearDown(migrated.close);
    await DriftUploadedImageRepository(migrated).save(_image('image-1', now));

    final version = await migrated.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 2);
    expect(await DriftUploadedImageRepository(migrated).getById('image-1'), isNotNull);
  });
}
