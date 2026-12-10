import 'dart:typed_data';

import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.gateway.dart';
import 'package:bedbug/infra/gateways/media/photo_picker/photo_picker.gateway.dart';
import 'package:bedbug/infra/resources/content/content/media_file_format.enum.dart';

/// Début d'un fichier JPEG, suivi d'un octet distinctif.
///
/// - [marker] : octet qui distingue les photos entre elles.
Uint8List fakeJpeg(int marker) {
  return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, marker]);
}

/// Début d'un fichier PNG, suivi d'un octet distinctif.
///
/// - [marker] : octet qui distingue les photos entre elles.
Uint8List fakePng(int marker) {
  return Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, marker]);
}

/// Fausse galerie : rend la photo réglée, ou `null` comme si l'utilisateur la fermait.
class FakePhotoPickerGateway implements PhotoPickerGateway {
  /// Crée un [FakePhotoPickerGateway].
  ///
  /// - [photo] : photo choisie par l'utilisateur, `null` s'il ferme la galerie.
  FakePhotoPickerGateway({this.photo});

  /// Photo choisie par l'utilisateur, `null` s'il ferme la galerie.
  Uint8List? photo;

  /// Nombre d'ouvertures de la galerie.
  int pickCount = 0;

  @override
  Future<Uint8List?> pick() async {
    pickCount++;
    return photo;
  }
}

/// Faux nettoyage : rend une photo fixe au format demandé, octet distinctif `0x00`, et garde les photos reçues.
class FakeImageSanitizerGateway implements ImageSanitizerGateway {
  /// Photos reçues, avant nettoyage.
  final List<Uint8List> received = [];

  @override
  Future<Uint8List> sanitize(Uint8List bytes, MediaFileFormat output) async {
    received.add(bytes);
    return output == MediaFileFormat.png ? fakePng(0) : fakeJpeg(0);
  }
}
