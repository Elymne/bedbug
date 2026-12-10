import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/disconnect_image_host/disconnect_image_host.usecase.dart';

/// Paramètres du [DisconnectImageHostUsecase].
class DisconnectImageHostParams extends Params {
  /// Crée des [DisconnectImageHostParams].
  ///
  /// - [kind] : hébergeur dont le compte est oublié.
  const DisconnectImageHostParams({required this.kind});

  /// Hébergeur dont le compte est oublié.
  final ImageHostKind kind;
}
