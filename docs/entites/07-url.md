# Les adresses vérifiées

Le scope `url` ne contient qu'un value object, `SafeUrl`, mais il protège tout le reste : c'est lui qui garantit qu'une
adresse reçue d'un pair va bien là où elle prétend aller.

Code : [`lib/infra/resources/url/safe_url/`](../../lib/infra/resources/url/safe_url/). Pas de repository : une
`SafeUrl` n'est jamais stockée telle quelle.

## Le problème

Les contenus voyagent de pair à pair : n'importe qui peut y glisser une adresse fabriquée pour **paraître** pointer vers
un site autorisé tout en chargeant un autre site.

```text
https://i.imgur.com@evil.com/photo.jpg     le domaine contacté est evil.com
https://i.imgur.com.evil.com/photo.jpg     sous-domaine de evil.com
https://і.imgur.com/photo.jpg              le premier « і » est cyrillique
https://127.0.0.1/photo.jpg                une adresse IP, pas un domaine
```

Avant de comparer un domaine à une liste (voir [05-content-reglages.md](05-content-reglages.md)), il faut être
**certain** que c'est ce domaine-là que le client HTTP contactera.

## `SafeUrl`

Fichier : [`safe_url.value_object.dart`](../../lib/infra/resources/url/safe_url/safe_url.value_object.dart).

| Champ  | Type     | Sens                                                                         |
| ------ | -------- | ---------------------------------------------------------------------------- |
| `url`  | `String` | Adresse complète, schéma et domaine en minuscules. C'est elle, et elle seule, qu'on charge |
| `host` | `String` | Domaine contacté, en minuscules (`i.imgur.com`)                              |

Une `SafeUrl` ne se crée qu'avec `SafeUrl.parse(raw)`, qui rend `null` au moindre doute. Le principe : **refuser
plutôt que corriger**. Normaliser une adresse douteuse, c'est risquer de ne pas la normaliser comme le client HTTP qui
la chargera.

### `SafeUrl.parse(raw)` refuse

- une adresse vide ou de plus de `maxSafeUrlLength` caractères ;
- tout caractère hors de l'ASCII imprimable de la RFC 3986 (espace, Unicode, `\` que les navigateurs lisent comme
  `/`…), ou un `%` mal formé ;
- tout autre schéma que `https://` ;
- une partie domaine qui contient un identifiant (`user@`), un port (`:8080`), une adresse IP ou un nom mal formé ;
- toute divergence avec l'analyseur d'URL de Dart : deux analyseurs qui ne lisent pas le même domaine, c'est
  précisément ce qu'exploitent les adresses piégées.

### `SafeUrl.isValidHostName(host)`

Un nom de domaine n'est accepté que sous sa forme ASCII canonique, en minuscules : au moins deux labels, chacun de 1 à
63 lettres, chiffres ou tirets (sans tiret aux bords), et un dernier label qui commence par une lettre. Cette dernière
règle écarte toutes les écritures d'adresses IP (`127.0.0.1`, `0x7f.0.0.1`), qui finissent par un chiffre. Les noms
internationalisés ne passent que sous leur forme punycode (`xn--…`).

`DomainRule.parse` réutilise cette règle pour vérifier les domaines saisis par l'utilisateur.

## Les constantes

[`safe_url.config.dart`](../../lib/infra/resources/url/safe_url/safe_url.config.dart).

| Constante            | Valeur | Sens                                                                      |
| -------------------- | ------ | ------------------------------------------------------------------------- |
| `maxSafeUrlLength`   | 2048   | Large pour un média ou une page ; au-delà, c'est presque toujours un piège |
| `maxHostNameLength`  | 253    | Longueur maximale d'un nom de domaine (RFC 1035)                          |

## Qui s'en sert

- `UrlTrustPolicy.evaluate` : toute adresse `invalid` est refusée, quelle que soit la liste.
- La couche application, pour vérifier une saisie (`SafeUrlValidator`) ou charger un média vérifié.
- Les gateways qui contactent des adresses reçues (aperçus de liens, médias).

Le détail des appels est dans [../usecases/](../usecases/) et [../vues/](../vues/).
