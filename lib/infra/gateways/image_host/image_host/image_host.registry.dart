import 'package:bedbug/infra/gateways/image_host/image_host/image_host.gateway.dart';
import 'package:bedbug/infra/gateways/image_host/image_host/image_host.gateway.dropbox.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider du [ImageHostRegistry], qui réunit une implémentation par hébergeur.
final imageHostRegistryProvider = Provider<ImageHostRegistry>((ref) {
  return ImageHostRegistry([ref.read(dropboxImageHostGatewayProvider)]);
});

/// Ensemble des hébergeurs d'images connus de l'app, une implémentation de [ImageHostGateway] par [ImageHostKind].
///
/// Plusieurs hébergeurs cohabitent, et l'utilisateur choisit le sien : un use case reçoit ce registre plutôt qu'un
/// gateway précis, et retrouve l'implémentation à partir du [ImageHostKind] d'un compte ou d'une image. Ajouter un
/// hébergeur revient à ajouter son implémentation dans [imageHostRegistryProvider].
class ImageHostRegistry {
  /// Crée un [ImageHostRegistry].
  ///
  /// - [_gateways] : une implémentation par hébergeur, sans doublon de [ImageHostKind].
  ImageHostRegistry(this._gateways);

  /// Une implémentation par hébergeur.
  final List<ImageHostGateway> _gateways;

  /// Retourne tous les hébergeurs, dans l'ordre où l'app les propose.
  List<ImageHostGateway> all() {
    return List.unmodifiable(_gateways);
  }

  /// Retourne l'implémentation de l'hébergeur [kind].
  ///
  /// Chaque valeur de [ImageHostKind] a son implémentation : en manquer une est une erreur de programmation, pas un
  /// cas à gérer.
  ///
  /// - [kind] : hébergeur recherché.
  ImageHostGateway of(ImageHostKind kind) {
    return _gateways.firstWhere((gateway) => gateway.kind == kind);
  }
}
