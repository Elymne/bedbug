# Stockage et confiance

Deux réglages du scope `content`, chacun un value object à ligne unique : combien de place les contenus ont le droit
de prendre (`Storage`), et vers quels domaines ils ont le droit de pointer (`TrustSettings`).

Pourquoi des value objects ? Il n'y en a qu'un par téléphone, toujours remplacé en entier : rien à suivre dans le
temps, donc pas d'identité. En base, chacun occupe la ligne `singleRowId` de sa table.

## `Storage` : la place des contenus

Code : [`lib/infra/resources/content/storage/`](../../lib/infra/resources/content/storage/).

Les échanges passifs ajoutent des contenus sans que l'utilisateur ne fasse rien. Sans limite, ils finiraient par
remplir le téléphone.

| Champ            | Type              | Sens                                                       |
| ---------------- | ----------------- | ---------------------------------------------------------- |
| `maxSizeInBytes` | `int`             | Poids maximal de la base                                   |
| `strategy`       | `CleanupStrategy` | Ordre de suppression quand la limite est atteinte          |

Le poids **utilisé** n'en fait pas partie : ce n'est pas un réglage mais un constat, mesuré sur la base elle-même par
le repository. La limite porte sur le poids réel de la base (contenus, réactions, signatures, index), pas sur la somme
des `sizeInBytes`.

`copyWithMaxSizeInBytes(size)` change la limite sans toucher à la stratégie : c'est ce que fait l'écran de réglages.

### `CleanupStrategy`

| Valeur               | Entier | Sens                                                  |
| -------------------- | ------ | ----------------------------------------------------- |
| `byPriority`         | 0      | Supprimer par priorité : public, abonné, favori, possédé |
| `byDate`             | 1      | Supprimer les plus anciens d'abord                     |
| `byPriorityThenDate` | 2      | Priorité, puis date à priorité égale (défaut)          |

La stratégie est stockée, mais `EnforceStorageLimitUsecase` ne la lit pas encore : il supprime toujours les contenus
reçus du plus faible `survivalScore` au plus fort, le plus ancien d'abord à score égal, et ne touche jamais aux
contenus de l'utilisateur. Voir [../usecases/](../usecases/).

### Constantes

[`storage.config.dart`](../../lib/infra/resources/content/storage/storage.config.dart).

| Constante                      | Valeur            | Sens                                              |
| ------------------------------ | ----------------- | ------------------------------------------------- |
| `bytesPerMegabyte`             | 1 048 576         | L'unité montrée à l'utilisateur                   |
| `defaultMaxStorageSizeInBytes` | 100 Mo            | Plusieurs milliers de contenus                    |
| `storageLimitPresetsInBytes`   | 50, 100, 250 Mo   | Limites proposées d'office                        |
| `minStorageLimitInMegabytes`   | 1                 | Plus petite limite saisissable                    |
| `maxStorageLimitInMegabytes`   | 1000              | Plus grande limite saisissable                    |
| `defaultStorage`               | 100 Mo, défaut    | Réglage d'un téléphone qui n'a rien configuré     |

## `TrustSettings` : les domaines acceptés

Code : [`lib/infra/resources/content/trust_settings/`](../../lib/infra/resources/content/trust_settings/).

Un contenu reçu peut pointer n'importe où. Or un média s'affiche **tout seul** : le serveur qui l'héberge voit alors
l'adresse IP du téléphone. Un lien, lui, ne s'ouvre que sur un tap. Les deux ont donc chacun leur politique, et
l'utilisateur garde la main sur les deux.

```mermaid
classDiagram
    class TrustSettings {
        mediaPolicy : UrlTrustPolicy
        linkPolicy : UrlTrustPolicy
        isContentHidden(settings, mediaUrls, linkUrls)$
        policyOf(settings, family)$
        withRule(settings, family, level, rule)$
        withoutRule(settings, family, rule)$
    }
    class UrlTrustPolicy {
        trustedRules : List~DomainRule~
        greyRules : List~DomainRule~
        evaluate(policy, rawUrl)$ UrlTrust
    }
    class DomainRule {
        host
        isIncludingSubdomains
        parse(pattern)$
        patternOf(rule)$
        matches(rule, url)$
    }
    TrustSettings *-- "2" UrlTrustPolicy
    UrlTrustPolicy *-- DomainRule
    UrlTrustPolicy ..> SafeUrl : evaluate
```

Tout vit dans [`trust_settings.value_object.dart`](../../lib/infra/resources/content/trust_settings/trust_settings.value_object.dart) :
seul `TrustSettings` étend `ValueObject`.

| Champ         | Type             | Sens                                              |
| ------------- | ---------------- | ------------------------------------------------- |
| `mediaPolicy` | `UrlTrustPolicy` | Images, gifs, vidéos et aperçus de liens          |
| `linkPolicy`  | `UrlTrustPolicy` | Liens partagés                                    |

### `UrlTrustPolicy` : une whitelist et une greylist

| Champ          | Type               | Sens                                                       |
| -------------- | ------------------ | ---------------------------------------------------------- |
| `trustedRules` | `List<DomainRule>` | Whitelist : affiché ou ouvert directement                  |
| `greyRules`    | `List<DomainRule>` | Greylist : accepté, mais flouté ou soumis à confirmation   |

`UrlTrustPolicy.evaluate(policy, rawUrl)` est **le seul endroit** où une adresse reçue est confrontée aux listes. Il
rend un `UrlTrust` :

```mermaid
flowchart TD
    A[Adresse reçue] --> B{SafeUrl.parse}
    B -- refusée --> I[invalid : jamais chargée]
    B -- acceptée --> C{dans la greylist ?}
    C -- oui --> G[grey : floutée]
    C -- non --> D{dans la whitelist ?}
    D -- oui --> T[trusted : affichée]
    D -- non --> U[unknown]
```

La greylist est testée en premier : un domaine présent dans les deux listes est traité comme `grey`. En cas de doute,
la règle la plus prudente l'emporte.

### `DomainRule` : un domaine, avec ou sans ses sous-domaines

| Champ                   | Type     | Sens                                                  |
| ----------------------- | -------- | ----------------------------------------------------- |
| `host`                  | `String` | Domaine, en minuscules                                |
| `isIncludingSubdomains` | `bool`   | Couvre aussi les sous-domaines (`*.imgur.com`)        |

- `DomainRule.parse(pattern)` lit `i.imgur.com` ou `*.imgur.com`. Les caractères sont vérifiés **avant** la mise en
  minuscules : certains caractères Unicode deviennent des lettres ASCII une fois en minuscules (le signe kelvin `K`
  devient `k`), ce qui ferait passer une règle piégée pour une règle ordinaire. Les noms internationalisés doivent être
  en punycode, car leur forme Unicode est justement celle qui permet d'imiter un domaine. Le refus des suffixes publics
  (`co.uk`, `github.io`) n'est pas fait ici mais par le use case d'ajout, qui a la liste de ces suffixes.
- `DomainRule.matches(rule, url)` compare **label par label** : `evilimgur.com` n'est pas un sous-domaine
  d'`imgur.com`, parce que le test exige un point avant `imgur.com`.
- `DomainRule.patternOf(rule)` rend la forme affichée et stockée (`*.imgur.com`). En base, les quatre listes sont
  gardées sous cette forme, en JSON.

### Les règles de `TrustSettings`

- `isContentHidden(settings, mediaUrls:, linkUrls:)` : un contenu disparaît dès qu'**une seule** de ses adresses est
  `invalid` ou `unknown`. Seuls les domaines choisis par l'utilisateur ont leur place sur son téléphone.
  `DeleteUntrustedContentsUsecase` s'en sert avec `ContentUrlSummary`.
- `withRule(settings, family, level, rule)` range une règle dans une liste **et la retire de l'autre** : aucune
  modification ne peut laisser un domaine dans les deux listes. Sert aussi à déplacer une règle.
- `withoutRule(settings, family, rule)` retire une règle des deux listes.
- `policyOf(settings, family)` rend la politique d'une famille.

### Les enums

| Enum         | Valeurs                                  | Sens                                         |
| ------------ | ---------------------------------------- | -------------------------------------------- |
| `UrlFamily`  | `media`, `link`                          | Quelle politique appliquer                   |
| `TrustLevel` | `trusted`, `grey`                        | Dans quelle liste ranger une règle           |
| `UrlTrust`   | `invalid`, `trusted`, `grey`, `unknown`  | Résultat de `evaluate`                       |

Ces enums ne sont pas persistés tels quels : ils n'ont pas d'entier `value`.

### Constante

[`trust_settings.config.dart`](../../lib/infra/resources/content/trust_settings/trust_settings.config.dart) :
`defaultTrustSettings`, les listes d'un utilisateur qui n'a rien modifié. Quelques hébergeurs de médias connus
(`i.imgur.com`, `upload.wikimedia.org`, `media.giphy.com`…) et quelques sites pour les liens (`*.wikipedia.org`,
`*.youtube.com`, `github.com`…). Les greylists sont vides : c'est à chacun d'y mettre les domaines dont il accepte le
risque. Ces listes sont provisoires et à revoir avant la préproduction.

## Liens avec les autres données

- `UrlTrustPolicy.evaluate` s'appuie sur `SafeUrl` : voir [07-url.md](07-url.md).
- Les adresses confrontées viennent de `ContentUrlsExtension` et `ContentUrlSummary` : voir
  [01-content-contenus.md](01-content-contenus.md).
