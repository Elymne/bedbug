import 'package:bedbug/core/domain/value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';

/// Compte d'hébergeur d'images associé par l'utilisateur à l'app.
///
/// L'utilisateur se connecte sur la page de l'hébergeur : l'app ne voit jamais son mot de passe, elle ne reçoit qu'un
/// jeton d'accès, valable jusqu'à [expiresAt]. Un seul compte par hébergeur, toujours remplacé en entier à chaque
/// connexion : il n'a pas d'identité à suivre, c'est un value object.
class ImageHostAccount extends ValueObject {
  /// Crée un [ImageHostAccount].
  ///
  /// - [kind] : hébergeur du compte.
  /// - [accountId] : identifiant du compte chez l'hébergeur.
  /// - [username] : pseudo du compte chez l'hébergeur, affiché à l'utilisateur et utilisé pour le lien vers son
  ///   compte.
  /// - [accessToken] : jeton d'accès donné par l'hébergeur à la connexion.
  /// - [expiresAt] : date à laquelle l'hébergeur cesse d'accepter [accessToken].
  const ImageHostAccount({
    required this.kind,
    required this.accountId,
    required this.username,
    required this.accessToken,
    required this.expiresAt,
  });

  /// Hébergeur du compte.
  final ImageHostKind kind;

  /// Identifiant du compte chez l'hébergeur.
  final String accountId;

  /// Pseudo du compte chez l'hébergeur.
  final String username;

  /// Jeton d'accès donné par l'hébergeur à la connexion.
  ///
  /// Secret : il permet d'envoyer des images au nom de l'utilisateur. Il n'est jamais journalisé ni transmis aux
  /// pairs, et n'apparaît pas dans [toString].
  final String accessToken;

  /// Date à laquelle l'hébergeur cesse d'accepter [accessToken].
  final DateTime expiresAt;

  /// Indique si le jeton d'un compte expirant à [expiresAt] n'est plus accepté à la date [now].
  ///
  /// Un jeton expiré oblige l'utilisateur à se reconnecter avant d'envoyer une image : l'app le vérifie avant
  /// l'envoi plutôt que d'attendre le refus de l'hébergeur.
  ///
  /// - [expiresAt] : date d'expiration du jeton.
  /// - [now] : date de la vérification.
  static bool isExpired(DateTime expiresAt, DateTime now) {
    return !now.isBefore(expiresAt);
  }

  /// Retourne une copie de ce compte, avec les valeurs données à la place des siennes.
  ///
  /// Sert surtout à marquer un compte expiré quand l'hébergeur refuse son jeton avant la date prévue : le compte est
  /// gardé, pour afficher son pseudo et proposer de se reconnecter, mais n'est plus utilisé.
  ///
  /// - [expiresAt] : nouvelle date d'expiration du jeton.
  ImageHostAccount copyWith({DateTime? expiresAt}) {
    return ImageHostAccount(
      kind: kind,
      accountId: accountId,
      username: username,
      accessToken: accessToken,
      expiresAt: expiresAt ?? this.expiresAt,
    );
  }

  /// Deux comptes sont égaux quand toutes leurs valeurs le sont.
  ///
  /// - [other] : objet comparé.
  @override
  bool operator ==(Object other) {
    return other is ImageHostAccount &&
        other.kind == kind &&
        other.accountId == accountId &&
        other.username == username &&
        other.accessToken == accessToken &&
        other.expiresAt == expiresAt;
  }

  /// Empreinte cohérente avec [operator ==].
  @override
  int get hashCode {
    return Object.hash(kind, accountId, username, accessToken, expiresAt);
  }

  /// Décrit le compte sans son jeton, pour qu'un log ne puisse jamais le révéler.
  @override
  String toString() {
    return 'ImageHostAccount(${kind.name}, $username, expire le $expiresAt)';
  }
}
