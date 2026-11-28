import 'package:bedbug/infra/gateways/media/photo_picker/photo_picker.exception.dart';
import 'package:bedbug/infra/gateways/media/photo_picker/photo_picker.gateway.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// Provider du [ImagePickerPhotoPickerGateway].
final photoPickerGatewayProvider = Provider<PhotoPickerGateway>((ref) => ImagePickerPhotoPickerGateway(ImagePicker()));

/// Codes d'erreur de `image_picker` signalant un accès refusé à la galerie, selon le système.
const Set<String> _accessDeniedCodes = {'photo_access_denied', 'permission_denied'};

/// Implémentation de [PhotoPickerGateway] utilisant `image_picker`.
///
/// Sur Android récent et sur iOS 14+, le sélecteur du système ne donne accès qu'à la photo choisie : l'app ne voit
/// jamais le reste de la galerie. La photo est demandée sans redimensionnement : le nettoyage est fait à part, avec
/// des réglages qui ne dépendent pas du plugin.
class ImagePickerPhotoPickerGateway implements PhotoPickerGateway {
  /// Crée un [ImagePickerPhotoPickerGateway].
  ///
  /// - [_picker] : sélecteur de `image_picker`.
  ImagePickerPhotoPickerGateway(this._picker);

  /// Sélecteur de `image_picker`.
  final ImagePicker _picker;

  @override
  Future<Uint8List?> pick() async {
    try {
      final file = await _picker.pickImage(source: ImageSource.gallery, requestFullMetadata: false);
      if (file == null) {
        return null;
      }
      return await file.readAsBytes();
    } on PlatformException catch (error) {
      throw PhotoPickerException(
        'ImagePickerPhotoPickerGateway',
        error,
        isAccessDenied: _accessDeniedCodes.contains(error.code),
      );
    } on Exception catch (error) {
      throw PhotoPickerException('ImagePickerPhotoPickerGateway', error);
    }
  }
}
