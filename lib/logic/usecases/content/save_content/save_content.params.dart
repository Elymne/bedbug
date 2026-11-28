import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/content/content/content.entity.dart';
import 'package:bedbug/logic/usecases/content/save_content/save_content.usecase.dart';

/// Paramètres du [SaveContentUsecase].
class SaveContentParams extends Params {
  /// Crée des [SaveContentParams].
  ///
  /// - [content] : entité à persister.
  /// - [uploadedImageIds] : envois des photos que l'utilisateur publie avec ce contenu, vide sans photo envoyée.
  const SaveContentParams({required this.content, this.uploadedImageIds = const []});

  /// Contenu à persister.
  final Content content;

  /// Envois des photos que l'utilisateur publie avec ce contenu, vide sans photo envoyée depuis l'app.
  final List<String> uploadedImageIds;
}
