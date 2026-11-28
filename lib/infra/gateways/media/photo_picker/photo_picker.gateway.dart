import 'dart:typed_data';

/// Contrat de la sélection d'une photo dans la galerie du téléphone.
///
/// Isolé derrière une interface pour que le domaine décide quoi faire de la photo (la nettoyer, l'envoyer chez un
/// hébergeur) sans dépendre du plugin natif utilisé.
abstract class PhotoPickerGateway {
  /// Ouvre la galerie et retourne le contenu de la photo choisie, ou `null` si l'utilisateur la ferme sans choisir.
  ///
  /// La photo est rendue telle quelle, métadonnées comprises : c'est à l'appelant de la nettoyer avant de la diffuser.
  /// Lève une `PhotoPickerException` si la galerie ne peut pas être lue, avec `isAccessDenied` à `true` si
  /// l'utilisateur en refuse l'accès.
  Future<Uint8List?> pick();
}
