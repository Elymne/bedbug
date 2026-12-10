# Les librairies

Ce document liste chaque dépendance de [pubspec.yaml](../../pubspec.yaml) : à quoi elle sert dans BedBug, et où elle est
utilisée. Il explique aussi la place du code natif Kotlin.

## Le principe : une librairie reste dans sa couche

Une librairie qui parle à l'extérieur (réseau, plugin natif, base) n'est importée que dans **un** fichier de
l'infrastructure : l'implémentation qui porte son nom. `dio` n'apparaît que dans des fichiers `.gateway.dio.dart`, `gal`
que dans `media_gallery.gateway.gal.dart`.

Pourquoi ? Si un plugin est abandonné ou casse à une mise à jour de Flutter, on ne réécrit qu'un fichier. Le reste de
l'app ne connaît que l'interface (voir [03-interfaces.md](03-interfaces.md)).

Les librairies d'interface (formulaires, routes, rendu) sont, elles, dans `application/`, la seule couche qui connaît
Flutter.

## Les dépendances de l'app

### Socle

| Librairie | À quoi elle sert | Où |
| -------------------------- | ------------------------------------------------------------------------------- | ------------------------------------------------------------- |
| `flutter` | Le framework | `application/` |
| `flutter_riverpod` | État des écrans **et** injection des dépendances (voir [03-interfaces.md](03-interfaces.md)) | partout : chaque use case, repository et gateway a son provider |
| `go_router` | Navigation entre les écrans, routes déclarées en constantes | `application/router/app_router.dart`, puis `context.push…` dans les widgets |
| `reactive_forms` | Formulaires typés, avec leurs validators | `application/screens/create/`, `application/validators/`, composer de réaction… |
| `flutter_localizations` | Traductions des widgets Material (dates, boutons système) | `application/app_root.widget.dart` via `AppLocalizations` |
| `intl` | Formatage selon la langue ; utilisé par le code généré de `flutter gen-l10n` | `application/l10n/generated/` |
| `cupertino_icons` | Police d'icônes iOS ajoutée par le modèle Flutter | n'est importée nulle part (les icônes passent par `AppIcon`) |

Pourquoi Riverpod pour l'injection aussi ? Un seul outil pour l'état et les dépendances, et une seule façon de tout
remplacer dans les tests. Pourquoi `reactive_forms` ? Chaque champ est un `FormControl<T>` typé : on lit sa valeur sans
cast, et plusieurs widgets peuvent partager un même formulaire porté par un notifier (voir `CreateFormNotifier`).

### Stockage

| Librairie | À quoi elle sert | Où |
| ----------------------------- | ----------------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| `drift` | Base SQLite typée : tables écrites en SQL dans les `.table.drift`, requêtes en Dart | tous les `*.repository.drift.dart` et `*.mapper.drift.dart` |
| `drift_flutter` | Ouvre la base dans un isolate d'arrière-plan, au bon endroit sur le téléphone | `infra/resources/drift.database.dart` (`driftDatabase(...)`) |
| `sqlite3` | Accès brut à SQLite, pour régler `auto_vacuum` et les clés étrangères à l'ouverture | `infra/resources/drift.database.dart` (`configureSqlite`) |
| `shared_preferences` | Petites valeurs clé / valeur | `install_marker.repository.shared_preferences.dart`, `application/notifiers/locale.notifier.dart` |
| `shared_preferences_android` | Implémentation Android de `shared_preferences`, déclarée explicitement | jamais importée directement |
| `flutter_secure_storage` | Stockage chiffré par le système (Keystore, Keychain) pour les jetons d'hébergeur | `image_host_account.repository.secure_storage.dart` |
| `path_provider` | Dossier temporaire de l'app | `media_gallery.gateway.gal.dart` (une vidéo doit passer par un fichier) |

Pourquoi drift et SQLite ? Le fil, l'échange et le nettoyage du stockage trient et filtrent des milliers de contenus par
score. Le faire en SQL, avec des index, évite de tout charger en mémoire. Les choix de drift sont détaillés dans
[../repositories/](../repositories/).

### Réseau et médias

| Librairie | À quoi elle sert | Où |
| ------------------------- | --------------------------------------------------------------------------------- | -------------------------------------------------------------- |
| `dio` | Requêtes HTTP, avec limites de taille et sans redirection automatique | `media_http.gateway.dio.dart`, `og_metadata.gateway.dio.dart`, `image_host.gateway.imgur.dart` |
| `flutter_web_auth_2` | Ouvrir la page de connexion d'Imgur et récupérer le jeton au retour | `image_host.gateway.imgur.dart` |
| `image_picker` | Sélecteur de photo du système | `photo_picker.gateway.image_picker.dart` |
| `flutter_image_compress` | Réencoder une photo sans ses métadonnées, à une taille raisonnable | `image_sanitizer.gateway.flutter_image_compress.dart` |
| `gal` | Enregistrer une image ou une vidéo dans la galerie | `media_gallery.gateway.gal.dart` |
| `video_player` | Lire une vidéo distante | `application/widgets/media/app_remote_video.widget.dart` et son notifier |
| `url_launcher` | Ouvrir un lien dans le navigateur ou l'app concernée | `application/widgets/links/app_external_link.widget.dart`, `image_host_tile.widget.dart` |
| `public_suffix` | Liste des suffixes publics de Mozilla, embarquée dans `assets/data/` | `public_suffix.gateway.package.dart` |

### Interface

| Librairie | À quoi elle sert | Où |
| -------------------- | ------------------------------------------------------------------------------ | --------------------------------------------------------------------- |
| `flutter_svg` | Afficher les icônes SVG de `assets/icons/` | `application/widgets/icons/app_icon.widget.dart` (`AppIcon`) |
| `perfect_freehand` | Transformer les points d'un trait en contour de pinceau | `application/drawing/drawing_rasterizer.dart` |
| `flex_color_picker` | Sélecteur de couleur | `drawing_palette.widget.dart`, `app_ghost_color_selector.widget.dart` |
| `uuid` | Générer les identifiants des entités | `core/extensions/string_uuid_x.dart` (`UuidX.generate()`) |

`flex_color_picker` est bloquée en 3.x : la 4.x dépend d'un paquet dont les traductions ne sont pas celles de Flutter,
et le sélecteur plante. Le commentaire du `pubspec.yaml` l'explique.

## Les dépendances de développement

| Librairie | À quoi elle sert |
| ------------------ | -------------------------------------------------------------------------------------------------- |
| `flutter_test` | Tests unitaires, d'intégration et de widgets, dans `test/` |
| `integration_test` | Test sur un vrai téléphone : `integration_test/app_smoke_test.dart` |
| `flutter_lints` | Règles d'analyse de base, étendues dans `analysis_options.yaml` (largeur 120) |
| `build_runner` | Lance la génération de code |
| `drift_dev` | Génère le code de drift (`drift.database.g.dart`) à partir des `.table.drift` |

Après chaque changement d'un fichier `.drift`, il faut régénérer :

```text
dart run build_runner build --delete-conflicting-outputs
```

Et après chaque changement d'un fichier ARB :

```text
flutter gen-l10n
```

Les commandes complètes sont dans le [README](../../README.md) du projet.

## Le code natif Kotlin

Une partie de BedBug n'est pas en Dart : la radio Bluetooth. Elle est dans
`android/app/src/main/kotlin/com/example/bedbug/exchange/` (`ExchangeService`, `ExchangeRadio`, `BleDiscovery`,
`PeerConnection`, `LinkTuner`, `ExchangeChannels`…).

Pourquoi du code natif, et aucune librairie BLE dans le `pubspec.yaml` ? L'échange a besoin de canaux L2CAP et d'un
service de premier plan qui garde l'échange vivant quand l'app est fermée. Ce sont des briques d'Android, pilotées
directement depuis Kotlin.

Du côté Dart, ce code n'est vu qu'à travers `BlePeerLinkGateway` et `BleExchangeTransportGateway`, qui lui parlent par
des canaux Flutter. Le reste de l'app ne sait pas qu'il existe : Kotlin trouve des téléphones et déplace des octets,
toutes les décisions sont en Dart.

Tout est expliqué dans [../exchange/](../exchange/), en particulier [01-android.md](../exchange/01-android.md).
