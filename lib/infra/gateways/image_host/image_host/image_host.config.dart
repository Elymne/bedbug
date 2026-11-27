/// Client-ID de BedBug chez Imgur, injecté à la compilation (`--dart-define=IMGUR_CLIENT_ID=…`).
///
/// Il identifie l'app, pas l'utilisateur : chaque utilisateur se connecte ensuite à son propre compte. Il n'est pas
/// secret (il finit dans l'APK), mais il n'est pas commité pour qu'un fork ne consomme pas le quota de BedBug. Vide
/// quand il n'est pas fourni : Imgur est alors indisponible dans ce build.
const String imgurClientId = String.fromEnvironment('IMGUR_CLIENT_ID');

/// Schéma de l'adresse de retour vers l'app après la connexion chez un hébergeur.
///
/// Déclaré aussi dans `AndroidManifest.xml` (activité `CallbackActivity` de `flutter_web_auth_2`) : les deux doivent
/// rester identiques.
const String imageHostCallbackScheme = 'fr.bedbug';

/// Adresse de retour enregistrée chez Imgur pour BedBug.
///
/// Doit être identique à celle saisie dans la fiche de l'app sur `api.imgur.com/oauth2/addclient`.
const String imgurCallbackUrl = '$imageHostCallbackScheme://oauth/imgur';

/// Durée maximale pendant laquelle l'app garde un jeton d'hébergeur, quelle que soit la durée annoncée par celui-ci.
///
/// Au-delà, l'utilisateur doit se reconnecter : un jeton oublié sur un téléphone perdu ne sert pas indéfiniment.
const Duration imageHostAccountMaxLifetime = Duration(days: 30);
