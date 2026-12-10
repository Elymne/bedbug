# Scope `settings`

Les réglages de l'utilisateur, et une petite marque qui détecte une installation neuve. Retour au
[sommaire](README.md). Les champs de `UserSettings` sont dans [../entites/](../entites/).

| Repository | Stockage | Pourquoi ce stockage |
| ------------------------- | --------------------------------- | ------------------------------------------------ |
| `UserSettingsRepository` | drift, table `user_settings_store` | Lu par les use cases, contient des listes |
| `InstallMarkerRepository` | `shared_preferences`, clé `install_marker` | Doit disparaître à la désinstallation, sur les deux systèmes |

## `UserSettingsRepository`

Fichiers :
[`user_settings.repository.dart`](../../lib/infra/resources/settings/user_settings/user_settings.repository.dart),
[`user_settings.repository.drift.dart`](../../lib/infra/resources/settings/user_settings/user_settings.repository.drift.dart),
[`user_settings.mapper.drift.dart`](../../lib/infra/resources/settings/user_settings/user_settings.mapper.drift.dart).

Un seul jeu de réglages, toujours remplacé en entier : c'est une table à une ligne (voir
[01-base.md](01-base.md#les-tables-à-une-seule-ligne)).

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ------- | ------------------------------------------------------ | -------------------------------------------- |
| `get` | Les réglages, ou `null` s'ils n'ont jamais été enregistrés | `GetSettingsUsecase` |
| `save` | Remplace les réglages (`insertOnConflictUpdate` sur la ligne `0`) | `GetSettingsUsecase`, `SaveSettingsUsecase` |

La ligne contient les URL et mots bloqués (deux listes JSON), la publication anonyme par défaut, et l'échange activé.
Ce dernier permet de relancer l'échange tout seul au démarrage suivant (voir [../exchange/](../exchange/)).

`defaultUserSettings` (`user_settings.config.dart`) sert de point de départ tant que rien n'est enregistré : aucun
blocage, publication signée, échange coupé. Le choix du défaut appartient au use case, pas au repository.

## `InstallMarkerRepository`

Fichiers :
[`install_marker.repository.dart`](../../lib/infra/resources/settings/install_marker/install_marker.repository.dart),
[`install_marker.repository.shared_preferences.dart`](../../lib/infra/resources/settings/install_marker/install_marker.repository.shared_preferences.dart).

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ---------- | -------------------------------------------- | -------------------------------------------- |
| `isMarked` | Indique si la marque est déjà posée | `ForgetPreviousInstallAccountsUsecase` |
| `mark` | Pose la marque | `ForgetPreviousInstallAccountsUsecase` |

**Le besoin.** Sur iOS, le Keychain survit à la désinstallation de l'app. Un compte d'hébergeur d'images (voir
[07-image-host.md](07-image-host.md)) réapparaîtrait donc après une réinstallation, alors que toutes les autres données
ont disparu. La marque, elle, vit dans les préférences de l'app, effacées à la désinstallation sur les deux systèmes.
Son absence révèle une installation neuve, ou des données effacées.

`ForgetPreviousInstallAccountsUsecase`, lancé depuis l'écran de démarrage, fait ceci :

```dart
if (await _installMarkerRepository.isMarked()) {
  return const Right(null);
}
await _accountRepository.deleteAll();
await _installMarkerRepository.mark();
```

L'ordre compte : si l'oubli des comptes échoue, la marque reste absente, et le nettoyage est retenté au démarrage
suivant.

**L'implémentation.** Pas de `guardDrift` ici : chaque méthode attrape elle-même les `Exception` de
`SharedPreferences` et les relance en `DatasourceException`. Le contrat reste le même pour les use cases. Voir aussi
[08-autres-stockages.md](08-autres-stockages.md).
