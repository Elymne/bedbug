import 'dart:typed_data';

import 'package:bedbug/core/domain/value_object.dart';
import 'package:bedbug/infra/resources/content/content/media_file_format.enum.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';

/// Contrat d'un hébergeur d'images sur lequel l'utilisateur publie depuis son propre compte.
///
/// L'app ne garde aucune image sur un serveur à elle : elle les dépose chez un hébergeur reconnu, qui les stocke, les
/// modère et en répond. Les hébergeurs disponibles changeront avec le temps : chacun est une implémentation de ce
/// contrat, et le reste de l'app ne connaît que lui.
abstract class ImageHostGateway {
  /// Hébergeur couvert par cette implémentation.
  ImageHostKind get kind;

  /// Indique si l'hébergeur est utilisable dans ce build.
  ///
  /// Un hébergeur peut demander un identifiant d'app fourni à la compilation : sans lui, l'app le propose grisé au
  /// lieu d'échouer à la connexion.
  bool isAvailable();

  /// Ouvre la page de connexion de l'hébergeur et retourne le compte auquel l'utilisateur a donné accès.
  ///
  /// La page est celle de l'hébergeur : l'app ne voit jamais le mot de passe. L'utilisateur sans compte peut le créer
  /// depuis cette même page. Lève une `ImageHostException` : `cancelled` si l'utilisateur ferme la page, `network` si
  /// l'hébergeur est injoignable.
  Future<ImageHostAccount> connect();

  /// Retourne l'adresse de la page d'inscription de l'hébergeur.
  ///
  /// Proposée à l'utilisateur sans compte, à côté de la connexion, pour qu'il crée le sien avant de revenir.
  Uri signUpUrl();

  /// Retourne l'adresse de la page de [account] chez l'hébergeur.
  ///
  /// L'utilisateur y retrouve les images qu'il a envoyées, et peut y retirer l'accès donné à l'app.
  ///
  /// - [account] : compte de l'utilisateur chez cet hébergeur.
  Uri accountUrl(ImageHostAccount account);

  /// Retourne [account] avec un nouveau jeton d'accès, obtenu grâce à son jeton de renouvellement.
  ///
  /// Le jeton d'accès ne vit que quelques heures : il est renouvelé sans rien demander à l'utilisateur, tant que
  /// l'hébergeur accepte le jeton de renouvellement. Lève une `ImageHostException` : `unauthorized` si l'utilisateur
  /// a retiré l'accès de l'app et doit se reconnecter, `network` ou `rateLimited` si l'hébergeur ne peut pas
  /// répondre.
  ///
  /// - [account] : compte dont le jeton d'accès a expiré ou va expirer.
  Future<ImageHostAccount> refresh(ImageHostAccount account);

  /// Vérifie auprès de l'hébergeur qu'il accepte encore le jeton de [account].
  ///
  /// Un jeton peut être retiré avant sa date d'expiration, par exemple quand l'utilisateur retire l'accès de l'app
  /// depuis son compte. Lève une `ImageHostException` : `unauthorized` si le jeton est refusé, `network` ou
  /// `rateLimited` si l'hébergeur ne peut pas répondre.
  ///
  /// - [account] : compte de l'utilisateur chez cet hébergeur.
  Future<void> verify(ImageHostAccount account);

  /// Envoie l'image [bytes] sur le compte [account] et retourne son adresse publique.
  ///
  /// L'image doit déjà être nettoyée (métadonnées retirées, taille réduite) : le gateway l'envoie telle quelle. Lève
  /// une `ImageHostException` si l'hébergeur refuse ou ne répond pas.
  ///
  /// - [account] : compte de l'utilisateur, avec un jeton encore valide.
  /// - [bytes] : contenu de l'image.
  /// - [format] : format vérifié de l'image.
  Future<HostedImage> upload(ImageHostAccount account, Uint8List bytes, MediaFileFormat format);

  /// Supprime chez l'hébergeur l'image identifiée par [deleteHandle], depuis le compte [account].
  ///
  /// L'hébergeur demande le jeton du compte qui a envoyé l'image : une image envoyée pendant que l'utilisateur était
  /// connecté ne peut plus être supprimée une fois son compte oublié, jusqu'à ce qu'il se reconnecte. Une image déjà
  /// absente chez l'hébergeur compte comme supprimée. Lève une `ImageHostException` si l'hébergeur refuse ou ne
  /// répond pas.
  ///
  /// - [account] : compte de l'utilisateur, avec un jeton encore valide.
  /// - [deleteHandle] : code de suppression rendu par [upload].
  Future<void> delete(ImageHostAccount account, String deleteHandle);
}

/// Image déposée chez un hébergeur.
class HostedImage extends ValueObject {
  /// Crée un [HostedImage].
  ///
  /// - [url] : adresse publique de l'image, mise dans le contenu et transmise aux pairs.
  /// - [deleteHandle] : code de suppression donné par l'hébergeur.
  const HostedImage({required this.url, required this.deleteHandle});

  /// Adresse publique de l'image, mise dans le contenu et transmise aux pairs.
  final String url;

  /// Code de suppression donné par l'hébergeur.
  ///
  /// Gardé pour soi : chez certains hébergeurs, il suffit à supprimer l'image. Il reste sur l'appareil de
  /// l'auteur, n'est jamais transmis aux pairs, et n'apparaît pas dans [toString].
  final String deleteHandle;

  /// Deux images sont égales quand leur adresse et leur code de suppression le sont.
  ///
  /// - [other] : objet comparé.
  @override
  bool operator ==(Object other) {
    return other is HostedImage && other.url == url && other.deleteHandle == deleteHandle;
  }

  /// Empreinte cohérente avec [operator ==].
  @override
  int get hashCode {
    return Object.hash(url, deleteHandle);
  }

  /// Décrit l'image sans son code de suppression, pour qu'un log ne puisse jamais le révéler.
  @override
  String toString() {
    return 'HostedImage($url)';
  }
}
