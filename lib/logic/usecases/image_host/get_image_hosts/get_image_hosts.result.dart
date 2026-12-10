import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.usecase.dart';

/// Hébergeur d'images tel que les réglages le présentent, rendu par le [GetImageHostsUsecase].
class ImageHostOverview {
  /// Crée un [ImageHostOverview].
  ///
  /// - [kind] : hébergeur présenté.
  /// - [isAvailable] : `false` quand ce build ne peut pas s'y connecter.
  /// - [signUpUrl] : page d'inscription de l'hébergeur.
  /// - [account] : compte associé, `null` si l'utilisateur ne s'est pas connecté.
  /// - [accountUrl] : page du compte associé chez l'hébergeur, `null` sans compte.
  /// - [isExpired] : `true` quand le jeton du compte n'est plus accepté et qu'il faut se reconnecter.
  const ImageHostOverview({
    required this.kind,
    required this.isAvailable,
    required this.signUpUrl,
    this.account,
    this.accountUrl,
    this.isExpired = false,
  });

  /// Hébergeur présenté.
  final ImageHostKind kind;

  /// `false` quand ce build ne peut pas s'y connecter : l'hébergeur est proposé grisé.
  final bool isAvailable;

  /// Page d'inscription de l'hébergeur, pour l'utilisateur qui n'a pas encore de compte.
  final Uri signUpUrl;

  /// Compte associé, `null` si l'utilisateur ne s'est pas connecté.
  final ImageHostAccount? account;

  /// Page du compte associé chez l'hébergeur, `null` sans compte.
  final Uri? accountUrl;

  /// `true` quand le jeton du compte n'est plus accepté et qu'il faut se reconnecter.
  final bool isExpired;
}
