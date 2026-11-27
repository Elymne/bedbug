/// Hébergeur d'images auquel l'utilisateur peut associer son propre compte.
///
/// L'app ne stocke jamais les images elle-même : elle les envoie chez un hébergeur reconnu, depuis le compte de
/// l'utilisateur, pour que la responsabilité et la modération des images restent chez cet hébergeur. La liste est
/// appelée à grandir : chaque valeur correspond à une implémentation de `ImageHostGateway`.
enum ImageHostKind {
  /// Imgur (`imgur.com`), connecté par OAuth 2.
  imgur(0);

  const ImageHostKind(this.value);

  /// Valeur entière persistée. Stable indépendamment de l'ordre de déclaration.
  final int value;
}
