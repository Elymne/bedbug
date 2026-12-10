# Les paramètres

Code : `lib/application/screens/settings/`.

Routes : `/settings` et ses sous-routes (`/settings/signature`, `/settings/language`, …).

## Un menu, une page par réglage

`SettingsScreen` est un menu : une ligne par réglage, chacune ouvrant sa propre page. La description d'une ligne résume
la valeur quand elle tient en quelques mots (le pseudo, la langue), et le rôle du réglage sinon.

Chaque page de réglage est la même coquille, `SettingsSectionScreen` : un `AppPageHeader` avec retour, puis le widget
de la section dans un `ListView`. Le router la construit avec `_settingsSectionRoute(path, titleOf, section)` :

```dart
_settingsSectionRoute('trust', (l10n) => l10n.trustSettingsTitle, const TrustSection()),
```

Le titre est une **fonction** de `AppLocalizations`, résolue à chaque build : depuis la page de la langue, le titre suit
le changement de langue fait sur la page elle-même.

Pourquoi une page par réglage, et pas un long formulaire dépliable ? Chaque réglage a son propre rythme
d'enregistrement (au tap, à la validation, sur confirmation) et son propre notifier. Une page chacun garde ces
comportements séparés.

```mermaid
flowchart TD
    menu["SettingsScreen (statique)"]
    menu --> profileTile["SettingsProfileTile"]
    menu --> languageTile["SettingsLanguageTile"]
    menu --> menuTile["SettingsMenuTile × 7"]
    profileTile -. watch .-> localSig["LocalSignatureNotifier (global)"]
    languageTile -. watch .-> locale["LocaleNotifier (global)"]
    menuTile -->|push| sections["SettingsSectionScreen + section"]
```

| Ligne | Route | Section | Notifier observé |
| ----- | ----- | ------- | ---------------- |
| Profil | `/settings/signature` | `SignatureSection` | `LocalSignatureNotifier` |
| Langue | `/settings/language` | `LanguageSection` | `LocaleNotifier` |
| Publication | `/settings/publishing` | `PublishingSection` | `PublishingSectionNotifier` |
| Hébergeurs d'images | `/settings/image-hosts` | `ImageHostsSection` | `ImageHostsSectionNotifier` |
| Domaines autorisés | `/settings/trust` | `TrustSection` | `TrustSettingsNotifier` |
| Stockage | `/settings/storage` | `StorageSection` | `StorageSectionNotifier` |
| Mes posts | `/settings/own-contents` | `OwnContentsSection` | `OwnContentsSectionNotifier` |
| Statistiques d'échange | `/settings/exchange-stats` | `ExchangeStatsSection` | `ExchangeStatsSectionNotifier` |
| Debug | `/settings/debug` | `DebugSection` | — |

## Profil

`SignatureSection` attend la signature locale, puis affiche `AppSignatureForm` avec le bouton « Enregistrer ». Voir
[08-signature.md](08-signature.md#le-formulaire-de-profil--appsignatureform).

## Langue

`LanguageSection` liste les langues de `LocaleNotifier.supportedCodes` (`fr`, `es`, `it`, `ar`, `zh`), la langue active
cochée. La langue change dès le tap, sans bouton : `setLocale` met à jour l'état (toute l'app bascule, sens de lecture
compris pour l'arabe) puis l'enregistre dans `SharedPreferences`.

Chaque langue est écrite **dans sa propre langue** (`Español`, `العربية`), par l'extension `LocaleDisplayNameX` :
quelqu'un qui ne comprend pas la langue actuelle de l'app doit pouvoir retrouver la sienne. Ces noms ne passent donc pas
par les ARB.

`LocaleNotifier` part de la langue du téléphone si elle est proposée, sinon du français, puis applique la préférence
enregistrée si elle est toujours proposée. Voir [13-design-system.md](13-design-system.md#localisation).

## Publication

`PublishingSection` n'a qu'une case : « publier en anonyme par défaut ». Elle est enregistrée dès qu'elle change.

`PublishingSectionNotifier` (`GetSettingsUsecase`, `SaveSettingsUsecase`) applique une mise à jour **optimiste** : la
case est cochée tout de suite, puis enregistrée. En cas d'échec, elle revient à sa valeur précédente et l'état porte un
message, affiché en snackbar par un `ref.listen`.

Ce notifier n'est pas `autoDispose`. `PassiveExchangeNotifier` l'invalide quand il enregistre le choix d'échange : les
deux écrivent dans les mêmes `UserSettings`, et une copie périmée écraserait l'autre réglage. La page de création, elle,
relit le réglage elle-même à chaque ouverture (voir [04-creation.md](04-creation.md)).

## Hébergeurs d'images

`ImageHostsSection` rappelle le principe : les photos partent du compte de l'utilisateur, chez un hébergeur qui les
modère, et disparaissent de chez lui quand le post est supprimé. Puis une `ImageHostTile` par hébergeur :

| État de l'hébergeur | Tuile |
| ------------------- | ----- |
| Indisponible dans ce build | Grisée, avec l'explication |
| Sans compte | Se connecter, ou créer son compte chez l'hébergeur |
| Connecté | Le pseudo, le lien vers ses photos, la déconnexion (après confirmation) |
| Jeton expiré | Le pseudo, et la reconnexion |

`ImageHostsSectionNotifier` (`autoDispose`) :

| Méthode | Use case | Détail |
| ------- | -------- | ------ |
| `build` | `GetImageHostsUsecase`, puis `VerifyImageHostAccountsUsecase` sans attendre | La page s'affiche tout de suite ; un jeton retiré entre-temps fait passer la tuile en « connexion expirée » |
| `connect(kind)` | `ConnectImageHostUsecase` | `connectingKind` marque la tuile en cours le temps de la page de connexion ; une page fermée sans aller au bout n'affiche aucun message |
| `disconnect(kind)` | `DisconnectImageHostUsecase` | — |

Après chaque connexion ou déconnexion, les hébergeurs sont **relus en entier** : la page montre toujours ce qui est
réellement gardé sur l'appareil. L'écran de création ouvre aussi cette page quand l'utilisateur n'a pas de compte
utilisable (voir [04-creation.md](04-creation.md#lenvoi-de-photos--mediauploadbuttonnotifier)).

## Domaines autorisés

`TrustSection` règle ce que le téléphone a le droit de contacter, pour deux familles d'URLs : les médias et les liens.
Pour chacune, un `TrustPolicyEditor` affiche deux listes :

- la **whitelist** : affiché directement ;
- la **greylist** : flouté, affiché sur confirmation.

Un domaine classé nulle part est inconnu : ses contenus reçus sont **supprimés**. Un bouton remet les listes par défaut.

`TrustPolicyEditor` a un seul champ, local à son `State`, et deux boutons pour ranger la saisie dans l'une ou l'autre
liste. Les modifications passent par `TrustSettingsNotifier` (global), dont chaque méthode retourne `null` ou le message
d'erreur :

| Méthode | Use cases |
| ------- | --------- |
| `addRule(family, level, input)` | `ParseDomainRuleUsecase` (domaine mal formé, suffixe public trop large), puis enregistrement |
| `removeRule(family, rule)` | Enregistrement |
| `resetToDefaults()` | Enregistrement de `null` |

Chaque enregistrement (`SaveTrustSettingsUsecase`) s'applique aussitôt à tout le fil, puisque les tuiles et les médias
observent le même notifier. Puis `DeleteUntrustedContentsUsecase` supprime les contenus devenus inconnus, et le fil est
rechargé s'il y en a eu. Une saisie refusée reste dans le champ pour être corrigée. Voir
[11-notifiers-globaux.md](11-notifiers-globaux.md#trustsettingsnotifier).

## Stockage

`StorageSection` règle le poids maximal des contenus sur l'appareil. `StorageLimitEditor` propose une ligne par limite
prédéfinie (`storageLimitPresetsInBytes`) et une option « personnalisée » avec son champ en mégaoctets
(`NotEmptyValidator`, `StorageLimitValidator`).

- Une limite proposée s'applique **dès le tap**, comme la langue.
- La limite personnalisée attend une **validation** : appliquer chaque frappe supprimerait des contenus en passant par
  des valeurs que l'utilisateur n'a pas choisies.

L'état activé ou désactivé du champ personnalisé porte aussi le choix de l'option : activé, c'est l'option
personnalisée qui est sélectionnée.

`StorageSectionNotifier.setLimit` enregistre (`SaveStorageLimitUsecase`), puis applique tout de suite
(`RecalculateSurvivalScoresUsecase`, `EnforceStorageLimitUsecase`) : baisser la limite doit libérer l'espace sans
attendre le prochain échange. Le fil est rechargé si des contenus ont été supprimés. En cas d'échec d'enregistrement,
l'ancienne limite revient avec un message.

## Mes posts

`OwnContentsSection` liste les contenus publiés par l'utilisateur, **anonymes compris** : aucune recherche par auteur ne
les rattache à lui, c'est le seul endroit où les retrouver. Les posts anonymes portent un tag. Un tap ouvre le détail ;
la corbeille (`DeleteContentButton`) supprime après confirmation.

`OwnContentsSectionNotifier` (`GetOwnContentsUsecase`) est `autoDispose` : la liste est relue à chaque ouverture. La
publication et la suppression l'invalident aussi.

## Statistiques d'échange

`ExchangeStatsSection` affiche trois compteurs depuis le lancement de l'app : échanges réussis, échoués, contenus reçus.
Ils servent à vérifier d'un coup d'œil que le transfert fonctionne, sans encombrer la page d'échange.

`ExchangeStatsSectionNotifier` est un `Notifier` synchrone, sans use case et sans `autoDispose` : rien n'est enregistré,
les compteurs repartent de zéro au redémarrage. C'est `PassiveExchangeNotifier` qui l'alimente avec `addResult` après
chaque session. Les contenus d'une session en échec sont comptés aussi : ils restent acquis.

## Debug

`DebugSection` mène au journal des rencontres (`/settings/exchange-logs`). Voir
[06-echange.md](06-echange.md#le-journal-des-rencontres).

## Points d'attention

Trois notifiers rangés comme locaux (`PublishingSectionNotifier`, `ExchangeStatsSectionNotifier`,
`ExchangeLogsListNotifier`) sont aussi pilotés par `PassiveExchangeNotifier`, qui les invalide ou les alimente. Ils ne
sont observés que par un widget chacun, d'où leur place, mais ils doivent rester sans `autoDispose` pour que ces mises à
jour aient un sens.
