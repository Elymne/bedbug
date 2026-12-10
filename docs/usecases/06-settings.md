# Scope `settings` : les réglages personnels

`UserSettings` est un value object unique par téléphone, toujours remplacé en entier. Il porte aujourd'hui deux
réglages utilisés : publier en anonyme par défaut, et garder l'échange activé d'un lancement à l'autre. Il porte aussi
deux listes (`blockedUrls`, `blockedWords`) qu'aucun code de `lib/application/` ni de `lib/logic/` ne lit pour
l'instant. Le value object est décrit dans [`../entites/`](../entites/).

Les autres réglages ont leur propre scope, parce qu'ils ont leurs propres règles : la limite de stockage
([07-storage.md](07-storage.md)) et les listes de domaines ([08-trust.md](08-trust.md)).

Dossier : [`lib/logic/usecases/settings/`](../../lib/logic/usecases/settings/).

| Use case | En une ligne | Appelé par |
| --------------------- | ----------------------------------------------------- | ------------------------------------------------------------------- |
| `GetSettingsUsecase` | Lire les réglages, en créant ceux par défaut au besoin | `PassiveExchangeNotifier`, `CreateFormNotifier`, `PublishingSectionNotifier` |
| `SaveSettingsUsecase` | Remplacer les réglages | `PassiveExchangeNotifier`, `PublishingSectionNotifier` |

### `GetSettingsUsecase`

[`get_settings.usecase.dart`](../../lib/logic/usecases/settings/get_settings/get_settings.usecase.dart)

**Besoin.** Chaque lecteur doit obtenir des réglages complets, même au tout premier lancement. Si rien n'existe
encore, le use case **enregistre** `defaultUserSettings` avant de les rendre.

| | |
| ------------ | -------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `UserSettings` |
| Dépendances | `UserSettingsRepository` (`get`, puis `save` si absent) |
| Échecs | `invalidData`, `storageError`, `unknown` |

**Appelants.**

- `CreateFormNotifier` : pré-coche la case « anonyme » avec `isAnonymousByDefault` (repli sur `false` en cas d'échec).
- `PublishingSectionNotifier` : affiche le réglage dans les paramètres.
- `PassiveExchangeNotifier` : au démarrage, relance l'échange si `isExchangeEnabled` ; avant d'enregistrer un
  nouveau choix, relit les réglages pour ne modifier que ce champ.

À comparer avec `GetTrustSettingsUsecase`, qui **n'enregistre pas** ses valeurs par défaut, pour une raison expliquée
dans [08-trust.md](08-trust.md).

### `SaveSettingsUsecase`

[`save_settings.usecase.dart`](../../lib/logic/usecases/settings/save_settings/save_settings.usecase.dart)

**Besoin.** Enregistrer un changement de réglage. Le use case remplace le value object en entier : c'est à l'appelant
de partir des réglages actuels et de ne changer que son champ (`copyWith`).

| | |
| ------------ | ----------------------------------------------------- |
| Params | `settings` (le `UserSettings` complet) |
| Résultat | Les `UserSettings` enregistrés |
| Dépendances | `UserSettingsRepository.save` |
| Échecs | `invalidData`, `storageError`, `unknown` |

**Appelants.**

- `PublishingSectionNotifier` : bascule `isAnonymousByDefault`.
- `PassiveExchangeNotifier._saveChoice` : enregistre `isExchangeEnabled` quand l'utilisateur active ou coupe
  l'échange, ou quand le service Android s'arrête. L'échange reprend ainsi tout seul au lancement suivant (voir
  [`../exchange/`](../exchange/)).
