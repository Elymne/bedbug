import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';

/// Contrat du repository gardant les images envoyées par l'utilisateur chez un hébergeur.
///
/// Chaque envoi est gardé jusqu'à ce que l'image soit supprimée chez son hébergeur : c'est la seule trace du code qui
/// permet de la supprimer.
abstract class UploadedImageRepository {
  /// Enregistre un nouvel envoi [image].
  ///
  /// - [image] : envoi à enregistrer, sans contenu tant que celui-ci n'est pas publié.
  Future<void> save(UploadedImage image);

  /// Retourne l'envoi [id], ou `null` s'il n'existe pas.
  ///
  /// - [id] : identifiant de l'envoi.
  Future<UploadedImage?> getById(String id);

  /// Rattache les envois [ids] au contenu [contentId], qui vient d'être publié.
  ///
  /// - [ids] : identifiants des envois publiés avec le contenu.
  /// - [contentId] : identifiant du contenu publié.
  /// - [attachedAt] : date du rattachement.
  Future<void> attachToContent(List<String> ids, String contentId, DateTime attachedAt);

  /// Retourne les envois orphelins, dont l'image doit être supprimée chez son hébergeur, les plus anciens d'abord.
  ///
  /// Un envoi est orphelin quand son contenu n'existe plus, quelle que soit la raison de sa suppression, ou quand il
  /// n'a jamais été publié et date d'avant [unpublishedBefore] : l'utilisateur a abandonné la création, ou l'app a été
  /// fermée en cours de route.
  ///
  /// - [unpublishedBefore] : date avant laquelle un envoi jamais publié est abandonné.
  Future<List<UploadedImage>> getOrphans(DateTime unpublishedBefore);

  /// Oublie les envois [ids], une fois leur image supprimée chez l'hébergeur. Les envois déjà absents sont ignorés.
  ///
  /// - [ids] : identifiants des envois à oublier.
  Future<void> deleteMany(List<String> ids);
}
