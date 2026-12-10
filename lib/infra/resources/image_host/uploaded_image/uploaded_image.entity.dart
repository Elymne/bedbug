import 'package:bedbug/core/domain/entity.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';

/// Image que l'utilisateur a envoyée chez un hébergeur depuis l'app.
///
/// L'app garde chaque envoi pour pouvoir supprimer l'image chez l'hébergeur quand elle ne sert plus : son contenu a
/// été supprimé, ou elle n'a jamais été publiée. Sans cette trace, l'image resterait en ligne indéfiniment, et
/// visible chez tous les pairs qui ont reçu son adresse. [createdAt] est la date de l'envoi.
class UploadedImage extends Entity {
  /// Crée un [UploadedImage].
  ///
  /// - [id] : identifiant de l'envoi.
  /// - [createdAt] : date de l'envoi chez l'hébergeur.
  /// - [updatedAt] : date de dernière mise à jour, celle du rattachement au contenu.
  /// - [kind] : hébergeur de l'image.
  /// - [url] : adresse publique de l'image.
  /// - [deleteHandle] : code de suppression donné par l'hébergeur.
  /// - [contentId] : contenu publié avec l'image, `null` tant qu'il n'est pas publié.
  UploadedImage({
    required super.id,
    required super.createdAt,
    required super.updatedAt,
    required this.kind,
    required this.url,
    required this.deleteHandle,
    this.contentId,
  });

  /// Hébergeur de l'image.
  final ImageHostKind kind;

  /// Adresse publique de l'image, mise dans le contenu et transmise aux pairs.
  final String url;

  /// Code de suppression donné par l'hébergeur.
  ///
  /// Gardé pour soi : chez certains hébergeurs, il suffit à supprimer l'image. Il reste sur l'appareil de
  /// l'auteur, n'est jamais transmis aux pairs, et n'apparaît pas dans [toString].
  final String deleteHandle;

  /// Contenu publié avec l'image, `null` tant qu'il n'est pas publié.
  final String? contentId;

  /// Deux envois sont égaux quand toutes leurs valeurs le sont.
  ///
  /// - [other] : objet comparé.
  @override
  bool operator ==(Object other) {
    return other is UploadedImage &&
        other.id == id &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.kind == kind &&
        other.url == url &&
        other.deleteHandle == deleteHandle &&
        other.contentId == contentId;
  }

  /// Empreinte cohérente avec [operator ==].
  @override
  int get hashCode {
    return Object.hash(id, createdAt, updatedAt, kind, url, deleteHandle, contentId);
  }

  /// Décrit l'envoi sans son code de suppression, pour qu'un log ne puisse jamais le révéler.
  @override
  String toString() {
    return 'UploadedImage($id, ${kind.name}, $url, contenu: $contentId)';
  }
}
