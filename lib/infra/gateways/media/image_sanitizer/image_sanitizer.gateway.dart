import 'dart:typed_data';

import 'package:bedbug/infra/resources/content/content/media_file_format.enum.dart';

/// Contrat du nettoyage d'une photo avant sa diffusion.
///
/// Une photo prise avec un téléphone porte ses métadonnées : position GPS, date, modèle de l'appareil. Publiée
/// telle quelle, elle dirait où vit son auteur à tous ceux qui la reçoivent. Elle est donc réencodée avant de quitter
/// l'appareil, sans ses métadonnées et à une taille raisonnable. Isolé derrière une interface pour ne pas dépendre du
/// plugin natif utilisé.
abstract class ImageSanitizerGateway {
  /// Retourne [bytes] réencodée au format [output], sans aucune métadonnée, et réduite si elle est très grande.
  ///
  /// L'orientation indiquée par les métadonnées est appliquée aux pixels avant de les retirer, pour que la photo ne
  /// se retrouve pas couchée. Lève une `ImageSanitizerException` si l'image ne peut pas être lue.
  ///
  /// - [bytes] : contenu de la photo d'origine, dans n'importe quel format d'image lisible par le système (HEIC
  ///   compris).
  /// - [output] : format de la photo rendue, [MediaFileFormat.jpeg] ou [MediaFileFormat.png].
  Future<Uint8List> sanitize(Uint8List bytes, MediaFileFormat output);
}
