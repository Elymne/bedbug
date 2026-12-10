# Les réglages utilisateur

Le scope `settings` garde les réglages personnels qui ne concernent ni le stockage ni la confiance (ceux-là sont dans
le scope `content`, voir [05-content-reglages.md](05-content-reglages.md)).

Code : [`lib/infra/resources/settings/`](../../lib/infra/resources/settings/). Lecture et écriture :
[../repositories/](../repositories/).

## `UserSettings`

Fichier : [`user_settings.value_object.dart`](../../lib/infra/resources/settings/user_settings/user_settings.value_object.dart).

Un seul jeu de réglages par téléphone, toujours remplacé en entier : c'est un value object. En base, il occupe la ligne
`singleRowId` de la table `user_settings_store` (et non `user_settings`, qui générerait une classe `UserSettings` en
conflit avec celle-ci).

| Champ                  | Type           | Défaut  | Sens                                                       |
| ---------------------- | -------------- | ------- | ---------------------------------------------------------- |
| `blockedUrls`          | `List<String>` | vide    | Adresses bloquées (images, liens)                          |
| `blockedWords`         | `List<String>` | vide    | Mots bloqués dans les contenus                             |
| `isAnonymousByDefault` | `bool`         | `false` | Valeur initiale de la case « anonyme » à la publication    |
| `isExchangeEnabled`    | `bool`         | `false` | L'échange avec les téléphones proches est activé           |

Pourquoi ces deux booléens sont-ils stockés ?

- `isAnonymousByDefault` ne fixe que la valeur **proposée** : l'utilisateur décide à chaque publication.
- `isExchangeEnabled` permet à l'échange de **reprendre tout seul** au lancement suivant (voir
  [../exchange/README.md](../exchange/README.md)).

`blockedUrls` et `blockedWords` sont stockés, mais aucun use case ni écran ne les exploite encore.

`copyWith` modifie un ou plusieurs champs, pour l'écran de réglages.

### Constante

[`user_settings.config.dart`](../../lib/infra/resources/settings/user_settings/user_settings.config.dart) :
`defaultUserSettings`, aucun blocage, publication signée, échange coupé. Point de départ du premier enregistrement, et
repli tant que les réglages n'ont pas pu être lus.

## La marque d'installation

Le dossier [`install_marker/`](../../lib/infra/resources/settings/install_marker/) n'a pas d'entité : seulement un
repository (`InstallMarkerRepository`, implémenté avec `shared_preferences`) qui pose et lit un drapeau.

Son besoin : les données de l'app disparaissent à la désinstallation, mais pas le Keychain iOS. L'absence de la marque
révèle une installation neuve, et l'app oublie alors ce qui a survécu ailleurs (les comptes d'hébergeur d'images, voir
[09-image-host.md](09-image-host.md)), pour repartir de zéro sur les deux systèmes.
