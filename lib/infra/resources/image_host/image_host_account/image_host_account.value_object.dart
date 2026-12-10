import 'package:bedbug/core/domain/value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';

/// Compte d'hébergeur d'images associé par l'utilisateur à l'app.
///
/// L'utilisateur se connecte sur la page de l'hébergeur : l'app ne voit jamais son mot de passe, elle ne reçoit que
/// des jetons. Le jeton d'accès ([accessToken]) ne vit que quelques heures : l'app en redemande un avec le jeton de
/// renouvellement ([refreshToken]), sans rien demander à l'utilisateur, jusqu'à [expiresAt]. Un seul compte par
/// hébergeur, toujours remplacé en entier à chaque connexion : il n'a pas d'identité à suivre, c'est un value object.
class ImageHostAccount extends ValueObject {
  /// Crée un [ImageHostAccount].
  ///
  /// - [kind] : hébergeur du compte.
  /// - [accountId] : identifiant du compte chez l'hébergeur.
  /// - [username] : nom du compte chez l'hébergeur, affiché à l'utilisateur.
  /// - [accessToken] : jeton d'accès, envoyé à chaque demande faite à l'hébergeur.
  /// - [accessTokenExpiresAt] : date à laquelle l'hébergeur cesse d'accepter [accessToken].
  /// - [refreshToken] : jeton de renouvellement, qui permet d'obtenir un nouveau [accessToken].
  /// - [expiresAt] : date à partir de laquelle l'utilisateur doit se reconnecter.
  const ImageHostAccount({
    required this.kind,
    required this.accountId,
    required this.username,
    required this.accessToken,
    required this.accessTokenExpiresAt,
    required this.refreshToken,
    required this.expiresAt,
  });

  /// Hébergeur du compte.
  final ImageHostKind kind;

  /// Identifiant du compte chez l'hébergeur.
  final String accountId;

  /// Nom du compte chez l'hébergeur, affiché à l'utilisateur.
  final String username;

  /// Jeton d'accès, envoyé à chaque demande faite à l'hébergeur.
  ///
  /// Secret : il permet d'envoyer et de supprimer des images au nom de l'utilisateur. Il n'est jamais journalisé ni
  /// transmis aux pairs, et n'apparaît pas dans [toString].
  final String accessToken;

  /// Date à laquelle l'hébergeur cesse d'accepter [accessToken] : il faut alors en demander un nouveau.
  final DateTime accessTokenExpiresAt;

  /// Jeton de renouvellement, qui permet d'obtenir un nouveau [accessToken] sans que l'utilisateur se reconnecte.
  ///
  /// Secret, et plus précieux encore que [accessToken] puisqu'il n'expire pas de lui-même : jamais journalisé, jamais
  /// transmis, absent de [toString].
  final String refreshToken;

  /// Date à partir de laquelle l'utilisateur doit se reconnecter.
  ///
  /// L'app la fixe à la connexion, même si l'hébergeur accepterait [refreshToken] plus longtemps, et la ramène à
  /// maintenant quand l'hébergeur refuse les jetons avant la date prévue.
  final DateTime expiresAt;

  /// Indique si un compte expirant à [expiresAt] oblige l'utilisateur à se reconnecter à la date [now].
  ///
  /// Un compte expiré oblige l'utilisateur à se reconnecter avant d'envoyer une image : l'app le vérifie avant
  /// l'envoi plutôt que d'attendre le refus de l'hébergeur.
  ///
  /// - [expiresAt] : date d'expiration du compte.
  /// - [now] : date de la vérification.
  static bool isExpired(DateTime expiresAt, DateTime now) {
    return !now.isBefore(expiresAt);
  }

  /// Indique si un jeton d'accès expirant à [accessTokenExpiresAt] doit être renouvelé avant une demande faite à
  /// [now].
  ///
  /// Le jeton est renouvelé un peu avant son expiration ([margin]) : une demande longue, comme l'envoi d'une photo
  /// sur un réseau lent, ne doit pas être refusée en cours de route.
  ///
  /// - [accessTokenExpiresAt] : date d'expiration du jeton d'accès.
  /// - [now] : date de la demande.
  /// - [margin] : avance prise sur l'expiration.
  static bool isAccessTokenStale(DateTime accessTokenExpiresAt, DateTime now, Duration margin) {
    return !now.add(margin).isBefore(accessTokenExpiresAt);
  }

  /// Retourne une copie de ce compte, avec les valeurs données à la place des siennes.
  ///
  /// Sert à garder le nouveau jeton d'accès après un renouvellement, et à marquer un compte expiré quand l'hébergeur
  /// refuse ses jetons avant la date prévue : le compte est gardé, pour afficher son nom et proposer de se
  /// reconnecter, mais n'est plus utilisé.
  ///
  /// - [accessToken] : nouveau jeton d'accès.
  /// - [accessTokenExpiresAt] : date d'expiration du nouveau jeton d'accès.
  /// - [expiresAt] : nouvelle date d'expiration du compte.
  ImageHostAccount copyWith({String? accessToken, DateTime? accessTokenExpiresAt, DateTime? expiresAt}) {
    return ImageHostAccount(
      kind: kind,
      accountId: accountId,
      username: username,
      accessToken: accessToken ?? this.accessToken,
      accessTokenExpiresAt: accessTokenExpiresAt ?? this.accessTokenExpiresAt,
      refreshToken: refreshToken,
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
        other.accessTokenExpiresAt == accessTokenExpiresAt &&
        other.refreshToken == refreshToken &&
        other.expiresAt == expiresAt;
  }

  /// Empreinte cohérente avec [operator ==].
  @override
  int get hashCode {
    return Object.hash(kind, accountId, username, accessToken, accessTokenExpiresAt, refreshToken, expiresAt);
  }

  /// Décrit le compte sans ses jetons, pour qu'un log ne puisse jamais les révéler.
  @override
  String toString() {
    return 'ImageHostAccount(${kind.name}, $username, expire le $expiresAt)';
  }
}
