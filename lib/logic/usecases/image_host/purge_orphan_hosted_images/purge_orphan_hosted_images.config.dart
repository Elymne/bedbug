/// Délai au-delà duquel une image envoyée mais jamais publiée est supprimée chez son hébergeur.
///
/// Laisse à l'utilisateur le temps de finir son post, même en le reprenant plus tard, sans laisser en ligne
/// indéfiniment une image qu'il a abandonnée, ou envoyée juste avant que l'app soit fermée.
const Duration unpublishedImageLifetime = Duration(hours: 24);
