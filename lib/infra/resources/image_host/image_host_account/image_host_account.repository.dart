import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';

/// Contrat du repository gérant les [ImageHostAccount] associés par l'utilisateur.
///
/// Un compte au plus par hébergeur, toujours remplacé en entier à chaque connexion. Les comptes portent un jeton
/// secret : l'implémentation les garde chiffrés, hors de la base des contenus.
abstract class ImageHostAccountRepository {
  /// Retourne tous les comptes associés, expirés compris, dans l'ordre de [ImageHostKind].
  ///
  /// Un compte expiré reste listé : l'utilisateur doit voir qu'il est associé mais qu'il faut se reconnecter.
  Future<List<ImageHostAccount>> getAll();

  /// Retourne le compte associé à l'hébergeur [kind], ou `null` si aucun ne l'est.
  ///
  /// - [kind] : hébergeur recherché.
  Future<ImageHostAccount?> get(ImageHostKind kind);

  /// Enregistre [account], à la place du compte précédent du même hébergeur.
  ///
  /// - [account] : compte à enregistrer.
  Future<void> save(ImageHostAccount account);

  /// Oublie le compte associé à l'hébergeur [kind], et son jeton. Sans effet si aucun ne l'est.
  ///
  /// - [kind] : hébergeur dont le compte est oublié.
  Future<void> delete(ImageHostKind kind);

  /// Oublie tous les comptes associés, et leurs jetons.
  ///
  /// Sert à repartir d'une installation neuve : un compte ne doit pas survivre aux données de l'app qui l'utilisait.
  Future<void> deleteAll();
}
