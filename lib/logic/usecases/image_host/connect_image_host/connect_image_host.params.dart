import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.usecase.dart';

/// Paramètres du [ConnectImageHostUsecase].
class ConnectImageHostParams extends Params {
  /// Crée des [ConnectImageHostParams].
  ///
  /// - [kind] : hébergeur auquel se connecter.
  const ConnectImageHostParams({required this.kind});

  /// Hébergeur auquel se connecter.
  final ImageHostKind kind;
}
