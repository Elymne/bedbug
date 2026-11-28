/// Longueur, en pixels, à laquelle le plus petit côté d'une grande photo est ramené.
///
/// Une photo de téléphone dépasse souvent 4000 pixels de large : bien plus qu'un écran n'en affiche, et autant de
/// poids à envoyer puis à télécharger chez chaque pair. Une photo dont le plus petit côté est déjà plus court n'est
/// pas agrandie.
const int sanitizedImageShortestSide = 2048;

/// Qualité de réencodage JPEG d'une photo nettoyée, de 0 à 100.
///
/// Sans perte visible à l'écran, pour un poids bien moindre que l'original.
const int sanitizedImageQuality = 85;
