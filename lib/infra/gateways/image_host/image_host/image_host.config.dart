/// Nom de la variable du fichier `.env` qui porte l'App key de BedBug chez Dropbox.
///
/// L'App key identifie l'app, pas l'utilisateur : chaque utilisateur se connecte ensuite à son propre compte. Elle
/// n'est pas secrète (elle finit dans l'APK), mais elle n'est pas commitée pour qu'un fork ne se fasse pas passer pour
/// BedBug : `.env` est ignoré par git, et les betas l'écrivent depuis le secret GitHub du même nom. Absente ou vide,
/// Dropbox est indisponible dans ce build.
const String dropboxAppKeyVariable = 'DROPBOX_APP_KEY';

/// Schéma de l'adresse de retour vers l'app après la connexion chez un hébergeur.
///
/// Déclaré aussi dans `AndroidManifest.xml` (activité `CallbackActivity` de `flutter_web_auth_2`) : les deux doivent
/// rester identiques.
const String imageHostCallbackScheme = 'fr.bedbug';

/// Adresse de retour enregistrée chez Dropbox pour BedBug.
///
/// Doit être identique à celle saisie dans les « Redirect URIs » de l'app sur la console Dropbox. Dropbox n'accepte
/// une adresse qui n'est pas en `https` qu'avec PKCE, que le gateway utilise toujours.
const String dropboxCallbackUrl = '$imageHostCallbackScheme://oauth/dropbox';

/// Durée pendant laquelle l'app garde un compte d'hébergeur après la connexion, même si l'hébergeur accepterait ses
/// jetons plus longtemps.
///
/// Au-delà, l'utilisateur doit se reconnecter : un jeton oublié sur un téléphone perdu ne sert pas indéfiniment.
const Duration imageHostAccountMaxLifetime = Duration(days: 30);
