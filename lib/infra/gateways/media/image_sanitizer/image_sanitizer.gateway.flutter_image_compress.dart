import 'dart:typed_data';

import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.config.dart';
import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.exception.dart';
import 'package:bedbug/infra/gateways/media/image_sanitizer/image_sanitizer.gateway.dart';
import 'package:bedbug/infra/resources/content/content/media_file_format.enum.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [FlutterImageCompressImageSanitizerGateway].
final imageSanitizerGatewayProvider = Provider<ImageSanitizerGateway>((ref) {
  return FlutterImageCompressImageSanitizerGateway();
});

/// Implémentation de [ImageSanitizerGateway] utilisant `flutter_image_compress`.
///
/// Le plugin décode la photo avec le décodeur du système, ce qui couvre le HEIC des iPhone, puis la réencode : seuls
/// les pixels sont recopiés, les métadonnées ne passent pas (`keepExif` à `false`). Le plugin réduit la photo jusqu'à
/// ce que son plus petit côté atteigne la longueur demandée, sans jamais l'agrandir.
class FlutterImageCompressImageSanitizerGateway implements ImageSanitizerGateway {
  /// Crée un [FlutterImageCompressImageSanitizerGateway].
  FlutterImageCompressImageSanitizerGateway();

  @override
  Future<Uint8List> sanitize(Uint8List bytes, MediaFileFormat output) async {
    final format = switch (output) {
      MediaFileFormat.jpeg => CompressFormat.jpeg,
      MediaFileFormat.png => CompressFormat.png,
      _ => throw ImageSanitizerException('FlutterImageCompressImageSanitizerGateway', 'Format refusé : $output'),
    };
    try {
      return await FlutterImageCompress.compressWithList(
        bytes,
        minWidth: sanitizedImageShortestSide,
        minHeight: sanitizedImageShortestSide,
        quality: sanitizedImageQuality,
        format: format,
        keepExif: false,
      );
    } on Exception catch (error) {
      throw ImageSanitizerException('FlutterImageCompressImageSanitizerGateway', error);
    }
  }
}
