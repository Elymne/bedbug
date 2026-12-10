# Scope `trust` : les domaines que le téléphone peut contacter

Un média s'affiche tout seul, et le serveur qui l'héberge voit alors l'adresse IP du téléphone. Un contenu reçu d'un
inconnu peut donc servir à pister son lecteur. BedBug ne contacte que les domaines que l'utilisateur a choisis, rangés
dans deux politiques (médias et liens), chacune avec une whitelist et une greylist.

La règle d'évaluation elle-même (`UrlTrustPolicy.evaluate`, `DomainRule.parse`, `TrustSettings.isContentHidden`,
`withRule`) est une méthode statique des value objects, décrite dans [`../entites/`](../entites/). Ce scope ne fait
que l'appliquer : lire et enregistrer les listes, valider une règle saisie, et supprimer ce qui n'est plus accepté.
L'application de la politique au chargement d'un média est dans [`FetchMediaUsecase`](01-content.md#fetchmediausecase).

Dossier : [`lib/logic/usecases/trust/`](../../lib/logic/usecases/trust/).

| Use case | En une ligne | Appelé par |
| ------------------------------- | ------------------------------------------------------ | --------------------------------------------------------- |
| `GetTrustSettingsUsecase` | Lire les listes, ou celles par défaut | `TrustSettingsNotifier` |
| `ParseDomainRuleUsecase` | Transformer une saisie en règle sûre | `TrustSettingsNotifier` |
| `SaveTrustSettingsUsecase` | Enregistrer les listes, ou revenir aux défauts | `TrustSettingsNotifier` |
| `DeleteUntrustedContentsUsecase` | Supprimer les contenus reçus qui sortent des listes | `SplashNotifier`, `PassiveExchangeNotifier`, `TrustSettingsNotifier` |

## Ajouter une règle

```mermaid
sequenceDiagram
  participant N as TrustSettingsNotifier
  participant P as ParseDomainRuleUsecase
  participant G as PublicSuffixGateway
  participant S as SaveTrustSettingsUsecase
  participant D as DeleteUntrustedContentsUsecase
  participant DS as DeleteContentsService

  N->>P: saisie brute (domaine, *.domaine ou URL)
  P->>P: URL ? garder le domaine : DomainRule.parse
  P->>G: isPublicSuffix(host)
  P-->>N: DomainRule, ou invalidFormat / publicSuffix
  N->>N: TrustSettings.withRule(actuels, famille, liste, règle)
  N->>S: réglages complets
  N->>D: appliquer tout de suite
  D->>DS: contenus reçus hors listes
  N->>N: recharge le fil si au moins un contenu est parti
```

Retirer une règle ou revenir aux défauts suit le même chemin, sans `ParseDomainRuleUsecase`.

### `ParseDomainRuleUsecase`

[`parse_domain_rule.usecase.dart`](../../lib/logic/usecases/trust/parse_domain_rule/parse_domain_rule.usecase.dart)

**Besoin.** L'utilisateur garde la main sur ses listes, mais une règle mal choisie peut tout ouvrir : `*.github.io`
autoriserait les sites de tous les utilisateurs de GitHub, `co.uk` tous les sites britanniques. Ce use case est **le
seul** point d'entrée pour créer une règle.

- Une saisie contenant `://` est lue comme une URL : elle doit passer `SafeUrl.parse`, et seul son domaine est gardé,
  **sans** les sous-domaines. Un utilisateur colle plus volontiers une URL qu'il ne tape un domaine.
- Toute autre saisie est lue comme une règle écrite (`i.imgur.com` ou `*.imgur.com`) par `DomainRule.parse`, qui
  refuse les caractères piégés et les noms Unicode (le punycode est exigé).
- Le domaine ne doit pas être un **suffixe public**. Cette vérification demande la liste des suffixes publics, une
  source externe : c'est pourquoi elle est dans le use case (via `PublicSuffixGateway`) et pas dans `DomainRule.parse`,
  qui reste pure.

| | |
| ------------ | ----------------------------------------------------- |
| Params | `input` (saisie brute, `trim` appliqué) |
| Résultat | `DomainRule` |
| Dépendances | `PublicSuffixGateway` |

| Échec | Quand |
| --------------- | ---------------------------------------------------------- |
| `invalidFormat` | Ni domaine, ni `*.domaine`, ni URL https valide |
| `publicSuffix` | Le domaine est un suffixe public (`co.uk`, `github.io`…) |
| `unknown` | Erreur imprévue |

### `GetTrustSettingsUsecase`

[`get_trust_settings.usecase.dart`](../../lib/logic/usecases/trust/get_trust_settings/get_trust_settings.usecase.dart)

**Besoin.** Chaque média et chaque lien affichés passent par ces réglages.

**Règle notable : les défauts ne sont pas enregistrés.** S'il n'y a rien en base, le use case rend
`defaultTrustSettings` sans l'écrire. Ainsi, une future mise à jour des listes par défaut profite à tous ceux qui n'y
ont pas touché. C'est l'inverse de `GetSettingsUsecase` et `GetStorageUsecase`, qui enregistrent leurs défauts.

| | |
| ------------ | -------------------------------------------- |
| Params | `NoParams` |
| Résultat | `TrustSettings` |
| Dépendances | `TrustSettingsRepository.get` |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `TrustSettingsNotifier.build` |

`TrustSettingsNotifier` est global : les widgets de média, la publication de lien et les paramètres lisent la
politique à travers lui.

### `SaveTrustSettingsUsecase`

[`save_trust_settings.usecase.dart`](../../lib/logic/usecases/trust/save_trust_settings/save_trust_settings.usecase.dart)

**Besoin.** Chaque ajout, retrait ou changement de liste passe par ici. Revenir aux défauts **efface** les réglages
enregistrés (`clear`) plutôt que d'écrire une copie des listes par défaut, pour la même raison que ci-dessus.

| | |
| ------------ | ------------------------------------------------------------------- |
| Params | `settings` : les réglages complets, ou `null` pour revenir aux défauts |
| Résultat | Les `TrustSettings` en vigueur (ceux passés, ou `defaultTrustSettings`) |
| Dépendances | `TrustSettingsRepository` (`save` ou `clear`) |
| Échecs | `storageError`, `unknown` |
| Appelant | `TrustSettingsNotifier._save` (`addRule`, `removeRule`, `resetToDefaults`) |

### `DeleteUntrustedContentsUsecase`

[`delete_untrusted_contents.usecase.dart`](../../lib/logic/usecases/trust/delete_untrusted_contents/delete_untrusted_contents.usecase.dart)

**Besoin.** Le téléphone ne doit ni garder ni relayer ce que son utilisateur n'a pas accepté. Masquer ne suffirait
pas : les contenus continueraient d'occuper le stockage et d'être proposés aux pairs. Est supprimé tout contenu reçu
dont **au moins une** URL est `invalid` ou `unknown` (`TrustSettings.isContentHidden`). La greylist, elle, est acceptée.

**Pourquoi trois appelants ?** Les listes changent de deux façons : un échange apporte de nouveaux contenus, ou
l'utilisateur modifie ses listes. Le use case est donc appelé :

| Appelant | Moment |
| ------------------------- | ------------------------------------------------------------------------- |
| `PassiveExchangeNotifier` | Après chaque échange, **avant** le nettoyage du stockage : le nettoyage n'a pas à sacrifier un contenu accepté pour faire de la place à ceux-là |
| `TrustSettingsNotifier` | Après chaque enregistrement des listes ; un échec sera rattrapé au prochain démarrage |
| `SplashNotifier` | Au démarrage, en premier |

**Règles notables.**

- Les contenus de l'utilisateur ne sont jamais supprimés (le repository ne lit que les contenus reçus).
- Si les listes ne peuvent pas être lues, une exception remonte et **rien n'est supprimé** : une panne de lecture ne
  doit pas vider le téléphone. Si rien n'est enregistré, ce sont les listes par défaut qui s'appliquent.
- L'évaluation se fait en Dart : comparer des domaines label par label, ce que SQL ne sait pas faire. Pour rester
  léger, le repository ne rend que les adresses des contenus reçus qui en ont (`ContentUrlSummary`).
- La suppression passe par [`DeleteContentsService`](services.md#deletecontentsservice) : les contenus sont mémorisés
  comme déjà vus, sinon le prochain pair les renverrait aussitôt.

| | |
| ------------ | --------------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `int` : nombre de contenus supprimés |
| Dépendances | `ContentRepository.getReceivedUrlSummaries`, `TrustSettingsRepository`, `DeleteContentsService` |
| Échecs | `invalidData`, `storageError`, `unknown` (y compris traduits depuis le service) |
