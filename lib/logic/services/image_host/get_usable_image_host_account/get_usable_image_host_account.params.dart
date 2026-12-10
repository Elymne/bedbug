import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/services/image_host/get_usable_image_host_account/get_usable_image_host_account.service.dart';

/// Paramètres du [GetUsableImageHostAccountService].
class GetUsableImageHostAccountParams extends Params {
  /// Crée des [GetUsableImageHostAccountParams].
  ///
  /// - [kind] : hébergeur dont le compte est demandé.
  const GetUsableImageHostAccountParams({required this.kind});

  /// Hébergeur dont le compte est demandé.
  final ImageHostKind kind;
}
