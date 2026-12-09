# Les autres stockages

Presque tout est dans SQLite. Deux besoins y échappent volontairement : un secret qui doit être chiffré, et une marque
qui doit disparaître avec l'app. Ce document liste tout ce qui est écrit sur le téléphone hors de la base, et pourquoi.
Retour au [sommaire](README.md).

| Stockage | Paquet | Ce qui y est gardé | Par qui |
| ------------------------- | ------------------------ | ------------------------------------- | ------------------------------------------ |
| Base SQLite | `drift`, `drift_flutter` | Tout le reste | Les repositories `*.repository.drift.dart` |
| Stockage chiffré | `flutter_secure_storage` | Comptes d'hébergeur d'images (jetons) | `SecureStorageImageHostAccountRepository` |
| Préférences | `shared_preferences` | Marque d'installation | `SharedPreferencesInstallMarkerRepository` |
| Préférences | `shared_preferences` | Langue choisie | `LocaleNotifier` (couche application) |
| Fichier temporaire | `path_provider` | Une vidéo, le temps de l'enregistrer dans la galerie | `GalMediaGalleryGateway` |

## Le stockage chiffré

Utilisé par un seul repository, pour les jetons d'accès des hébergeurs d'images. Le détail (Keystore, Keychain,
exclusion des sauvegardes, clés par `value` d'enum) est dans
[07-image-host.md](07-image-host.md#imagehostaccountrepository).

Ses erreurs passent par `guardSecureStorage`
([`secure_storage.guard.dart`](../../lib/infra/resources/secure_storage.guard.dart)), le jumeau de `guardDrift` : les
`PlatformException` du système deviennent des `DatasourceException`, et les `DataException` du mapper passent telles
quelles.

**Quand l'utiliser ?** Seulement pour un secret : il ne garde que des chaînes, et ne se joint à rien. Une donnée qui
n'est pas secrète va dans la base.

## Les préférences

`shared_preferences` garde des paires clé-valeur simples. Deux usages :

**La marque d'installation** (`install_marker`), derrière `InstallMarkerRepository`. Les préférences sont effacées à la
désinstallation, sur Android comme sur iOS, contrairement au Keychain iOS. Leur absence révèle donc une installation
neuve. Le détail est dans [04-settings.md](04-settings.md#installmarkerrepository). L'implémentation n'a pas de garde
partagée : chaque méthode attrape ses `Exception` et les relance en `DatasourceException`.

**La langue de l'interface** (`locale`), lue et écrite directement par `LocaleNotifier`
([`locale.notifier.dart`](../../lib/application/notifiers/locale.notifier.dart)). Ce n'est pas un repository : le
notifier appelle `SharedPreferences` lui-même, sans use case ni `DatasourceException`. C'est une exception à la
règle « l'application n'appelle que des use cases ». Une langue retirée de l'app est ignorée à la relecture.

## Ce qui n'est pas un stockage

- **Le fichier temporaire de la galerie.** `GalMediaGalleryGateway` écrit une vidéo dans le dossier temporaire, la
  donne à la galerie, puis la supprime dans un `finally`. C'est un gateway, rien n'est gardé.
- **Le cache d'images de Flutter.** Les images distantes profitent du cache d'images de Flutter
  (`trusted_network_image.dart`), géré par le framework.
- **Les fichiers d'`assets/`.** La Public Suffix List (`assets/data/public_suffix_list.dat`) et la configuration
  (`assets/config/*.json`) sont livrées avec l'app, en lecture seule.

## Pourquoi pas tout dans SQLite ?

| Besoin | SQLite convient ? | Choix |
| ------------------------------------------------- | ------------------------------------------ | -------------------- |
| Données lues par des use cases, jointes, filtrées | Oui | drift |
| Réglages à une ligne, avec des listes | Oui : même base, mêmes tests en mémoire | drift (table à une ligne) |
| Secret qui ne doit jamais sortir de l'appareil | Non : le fichier n'est pas chiffré | `flutter_secure_storage` |
| Marque qui doit disparaître avec l'app | Oui aussi, mais une simple clé suffit | `shared_preferences` |
