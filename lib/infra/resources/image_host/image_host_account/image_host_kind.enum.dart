/// Hébergeur d'images auquel l'utilisateur peut associer son propre compte.
///
/// L'app ne stocke jamais les images elle-même : elle les envoie chez un hébergeur reconnu, depuis le compte de
/// l'utilisateur, pour que la responsabilité et la modération des images restent chez cet hébergeur. La liste est
/// appelée à grandir : chaque valeur correspond à une implémentation de `ImageHostGateway`.
///
/// La valeur 0 était Imgur, retiré parce qu'il refuse désormais les apps mobiles : elle n'est jamais réattribuée, pour
/// qu'une ancienne donnée ne soit pas prise pour un autre hébergeur.
enum ImageHostKind {
  /// Dropbox (`dropbox.com`), connecté par OAuth 2 avec PKCE.
  dropbox(1);

  const ImageHostKind(this.value);

  /// Valeur entière persistée. Stable indépendamment de l'ordre de déclaration.
  final int value;
}
