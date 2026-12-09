# Scope `signature`

Une signature est le style d'un auteur : pseudo, bedbug animé, couleur, liens, bio. Ce n'est pas une identité vérifiée.
Le téléphone garde la sienne et celles reçues des pairs, toutes dans la table `signatures`. Retour au
[sommaire](README.md). Les champs de `Signature` sont dans [../entites/](../entites/).

Fichiers :
[`signature.repository.dart`](../../lib/infra/resources/signature/signature/signature.repository.dart),
[`signature.repository.drift.dart`](../../lib/infra/resources/signature/signature/signature.repository.drift.dart),
[`signature.mapper.drift.dart`](../../lib/infra/resources/signature/signature/signature.mapper.drift.dart),
[`signature.config.dart`](../../lib/infra/resources/signature/signature/signature.config.dart).

## Deux identifiants réservés

| Identifiant | Constante | Stocké ? | Sens |
| ----------- | --------------------- | -------- | ------------------------------------------------------ |
| `local` | `localSignatureId` | Oui | La signature de l'utilisateur du téléphone |
| `anonymous` | `anonymousSignatureId` | Non | La signature des contenus anonymes, codée en dur |

La signature locale est **toujours** rangée sous `local`, quel que soit l'identifiant de l'entité. C'est le même
identifiant que le `signatureId` des contenus créés sur le téléphone : la signature configurée s'affiche donc sur eux
par simple jointure.

La signature anonyme (`anonymousSignature`, dans `signature.config.dart`) n'est jamais en base. Un contenu anonyme ne
doit rien révéler de son auteur, pas même une signature qu'il aurait pu modifier. Elle sert aussi de repli quand la
signature d'un auteur est inconnue.

## Les méthodes

| Méthode | Ce qu'elle fait, et pourquoi | Appelée par |
| ------------------------------ | ------------------------------------------------------------- | ------------------------------------------ |
| `getLocal` | La signature de l'utilisateur, ou `null` s'il ne l'a jamais configurée | `GetLocalSignatureUsecase`, `SaveLocalSignatureUsecase` |
| `getById` | Une signature par identifiant, ou `null` si inconnue | `GetSignatureUsecase` |
| `getAllWithPseudoStartingWith` | Les pseudos qui commencent par la saisie, triés, limités | `GetSignatureSuggestionsUsecase` |
| `saveLocal` | Enregistre la signature de l'utilisateur, à la place de la précédente | `SaveLocalSignatureUsecase` |
| `saveMany` | Enregistre en un lot les signatures reçues d'un pair | `ImportExchangeBundleUsecase` |

`SaveLocalSignatureUsecase` appelle `getLocal` avant `saveLocal` pour garder la date de création d'origine : le
repository remplace, il ne fusionne pas.

Il n'y a pas de `delete` : rien dans l'app ne supprime une signature.

## L'implémentation

**Suggestions de pseudo.** `getAllWithPseudoStartingWith` est appelée à chaque frappe, avec `maxSignatureSuggestions`
(4). SQLite filtre, trie et limite : seules les signatures retenues sont lues et converties.

```dart
final query = _database.select(table)
  ..where((row) => row.pseudo.like('$escapedPrefix%', escapeChar: _likeEscapeCharacter))
  ..orderBy([(row) => OrderingTerm(expression: row.pseudo.collate(Collate.noCase))])
  ..limit(limit);
```

- Ici, `LIKE` convient, contrairement à la recherche de contenus : un pseudo n'a que des lettres ASCII et des tirets,
  et le `LIKE` de SQLite ignore la casse de l'ASCII.
- La saisie est échappée (`\`, `%`, `_`) pour que les jokers restent des caractères littéraux.
- L'index `signatures_pseudo` est en `COLLATE NOCASE`, comme le tri.

**Écritures en upsert.** `saveLocal` utilise `insertOnConflictUpdate`, `saveMany` un `batch` de
`insertAllOnConflictUpdate`. Jamais de `REPLACE`, qui supprimerait puis réinsérerait la ligne et déclencherait les
cascades des tables qui la référencent.

**Une seule requête par lot.** L'import d'un échange regroupe les signatures de tous les contenus reçus, puis les écrit
en un `saveMany`, pas une par contenu.

## Le mapper

`SignatureDriftMapper` est dans son propre fichier parce que `DriftContentRepository` l'utilise aussi : il lit la
signature de l'auteur par jointure pour construire un `ContentDetailed`. La conversion est écrite une seule fois.

- `toCompanion(entity, id: ...)` accepte un identifiant de ligne différent de celui de l'entité : c'est ce qui permet à
  `saveLocal` d'écrire sous `local`.
- Les vitesses (`ghost_speed`, `avatar_frame_speed`) sont bornées à la relecture : une valeur hors bornes figerait ou
  ferait planter l'animation.
- Un réseau social inconnu (retiré depuis) est ignoré, au lieu de faire échouer toute la lecture.
- Les liens sociaux sont une `Map<int, String>` stockée en JSON (`IntStringMapConverter`), indexée par la `value` de
  `SocialNetwork`.

## Les constantes : `signature.config.dart`

| Constante | Valeur | Rôle |
| ----------------------------------- | -------------- | ------------------------------------------ |
| `localSignatureId` | `local` | Ligne de la signature locale |
| `anonymousSignatureId` | `anonymous` | Signature des contenus anonymes |
| `anonymousSignature` | — | La signature anonyme, jamais stockée |
| `minPseudoLength` / `maxPseudoLength` | 3 / 24 | Bornes du pseudo |
| `maxSignatureBioLength` | 250 | Longueur maximale de la bio |
| `maxAvatarFrames` | 6 | Frames maximum d'un bedbug animé |
| `min/maxAvatarFrameSpeed` | 0,25 / 4 | Bornes de la vitesse d'animation |
| `min/maxGhostSpeed` | 0,25 / 5 | Bornes de la vitesse de l'effet ghost |
| `signaturePrefix` | `s/` | Préfixe d'affichage d'un pseudo |

Les bornes de vitesse servent aussi à `ReactionDriftMapper` : une réaction porte le bedbug de son auteur.
