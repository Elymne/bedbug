# Les signatures

Une signature, c'est ce qui s'affiche au-dessus d'un contenu : un pseudo (`s/pseudo`), un petit bedbug animé, une
courte description, quelques réseaux. C'est ce qui donne du style aux auteurs.

Code : [`lib/infra/resources/signature/signature/`](../../lib/infra/resources/signature/signature/). Lecture et
écriture : [../repositories/](../repositories/).

## Ce n'est pas une identité

C'est la notion la plus importante de ce document. Sans serveur, **rien ne vérifie une signature** : n'importe qui peut
signer sous n'importe quel pseudo, avec le même bedbug et la même couleur. Une signature dit « voilà comment l'auteur
veut apparaître », jamais « voilà qui a écrit ça ».

Conséquences dans le modèle :

- `Content.signatureId` désigne une signature, mais ne prouve rien.
- Savoir si un contenu est **à nous** passe par `Content.isOwned` (l'origine, propre à chaque téléphone), jamais par
  la signature.
- Les liens vers les réseaux ne sont pas des URL libres, qui pourraient mener à du phishing, mais un identifiant sur
  un réseau connu (voir `SocialNetwork` plus bas).

La vraie notion d'utilisateur (identité, clés) est un autre sujet, prévu pour une version ultérieure.

## Les trois sortes d'identifiants

| `id`               | Qui                                     | Où elle vit                                   |
| ------------------ | --------------------------------------- | --------------------------------------------- |
| `local`            | L'utilisateur de ce téléphone           | En base, modifiable dans le profil            |
| `anonymous`        | Les contenus publiés en anonyme         | Codée en dur (`anonymousSignature`), jamais en base |
| `peer-<empreinte>` | Une signature reçue d'un pair           | En base                                       |

Pourquoi une empreinte pour les signatures reçues ? Un contenu reçu ne transporte pas d'identifiant d'auteur, seulement
une signature jointe. L'import calcule l'`id` à partir de **tous les champs visibles** de cette signature : deux
contenus portant exactement la même signature se retrouvent sous la même page `s/pseudo`, et la moindre différence
(une autre couleur) donne une autre signature. Cette empreinte n'a aucun rôle de sécurité : copier une signature suffit
déjà à s'en servir. Une signature reçue invalide est ignorée, et le contenu s'affiche en anonyme.

Le préfixe `peer-` (`peerSignatureIdPrefix`) empêche qu'une signature reçue prenne l'`id` `local` et s'affiche comme
celle de l'utilisateur.

La signature anonyme n'est jamais stockée : un contenu anonyme ne doit rien révéler de son auteur, pas même une
signature qu'il aurait modifiée. Elle sert aussi de repli quand l'auteur d'un contenu est inconnu du téléphone.

## `Signature`

Fichier : [`signature.entity.dart`](../../lib/infra/resources/signature/signature/signature.entity.dart).

| Champ              | Type                         | Sens                                                       |
| ------------------ | ---------------------------- | ---------------------------------------------------------- |
| `pseudo`           | `String`                     | Nom affiché `s/pseudo`                                     |
| `avatarFrames`     | `List<String>`               | Frames du bedbug, affichées tour à tour                    |
| `colorArgb`        | `int?`                       | Couleur de l'effet ghost (`0xAARRGGBB`), `null` pour celle de l'app |
| `ghostSpeed`       | `double`                     | Force du tremblement (multiplicateur, 1 = normal)          |
| `avatarFrameSpeed` | `double`                     | Vitesse de l'animation des frames                          |
| `bio`              | `String?`                    | Courte présentation, une ligne                             |
| `bioFont`          | `TextFont`                   | Police de la présentation                                  |
| `socialLinks`      | `Map<SocialNetwork, String>` | Identifiant sur chaque réseau, au plus un par réseau       |

### Le bedbug et ses frames

Le **bedbug** est l'icône de la signature : un kaomoji, des emojis, des symboles. Pas une image, du texte.

Il peut être **animé** : `avatarFrames` contient plusieurs versions du même bedbug, où quelques caractères changent
(un œil qui se ferme, un bras qui se lève). Les frames défilent à `avatarFrameSpeed`. Les frames voyagent avec la
signature : le pair qui la reçoit anime le bedbug sans connaître l'animation.

```dart
// Un bedbug fixe : une seule frame.
const ['(◕‿◕)']
// Un bedbug qui cligne : deux frames.
const ['(◕‿◕)', '(-‿-)']
```

L'**effet ghost** est un tremblement coloré appliqué au bedbug. La couleur est libre (color picker) et stockée comme un
entier, pour que le domaine ne dépende pas du type `Color` de Flutter.

### Les règles statiques

| Règle                        | Valide si                                                         | Pourquoi                                             |
| ---------------------------- | ----------------------------------------------------------------- | ---------------------------------------------------- |
| `isValidPseudo(pseudo)`      | Lettres non accentuées et tirets, 3 à 24 caractères               | Ni espace, ni chiffre, ni symbole : `s/pseudo` reste lisible et ne peut pas imiter un autre affichage |
| `isValidAvatarFrames(frames)`| 1 à `maxAvatarFrames` frames, chacune valide                      | Une animation démesurée alourdirait chaque échange   |
| `isValidAvatarText(text)`    | Non vide, sans suite de deux lettres ou plus (sauf `zzZ`)         | Un bedbug est une émote, pas un endroit où écrire un mot |
| `isValidBio(bio)`            | Une ligne, au plus `maxSignatureBioLength` runes                  | Une phrase pour se présenter, pas une biographie     |

`isValidAvatarText` tolère une lettre isolée, parce que les kaomojis en empruntent (`ω`, `Д`, `T_T`). Les lettres
comptées sont les alphabets latin (accentué et pleine chasse compris), grec et cyrillique.

Ces règles servent aux formulaires (`PseudoValidator`, `AvatarTextValidator`, `SignatureBioValidator`), à
l'enregistrement de la signature locale, et à l'import d'une signature reçue. `isValidAvatarFrames` vérifie aussi le
bedbug d'une réaction (voir [03-content-reactions.md](03-content-reactions.md)).

## Les enums

### `TextFont`

[`text_font.enum.dart`](../../lib/infra/resources/signature/signature/text_font.enum.dart). La police d'un texte
court : la présentation d'une signature, la bulle d'une réaction. Onze valeurs, de `standard` à `lakkiReddy`.

Seul l'entier est stocké et transmis, jamais la police : chaque téléphone embarque les mêmes polices. Le texte reste
léger et l'app marche sans connexion. `TextFont.fromValue` rend `standard` pour une valeur inconnue : un texte venu
d'une version plus récente reste lisible.

### `SocialNetwork`

[`social_network.enum.dart`](../../lib/infra/resources/signature/signature/social_network.enum.dart). Les réseaux
vers lesquels un auteur peut renvoyer : YouTube, Twitter, Twitch, DeviantArt, ArtStation, Pixiv, Bluesky, Ko-fi,
OnlyFans, GitHub, GitLab, LinkedIn.

Chaque réseau porte :

| Membre           | Sens                                                                   |
| ---------------- | ---------------------------------------------------------------------- |
| `value`          | Entier stable, persisté                                                |
| `urlTemplate`    | Modèle d'URL du profil, avec `{handle}`                                |
| `handlePattern`  | Expression régulière d'un identifiant valide sur ce réseau             |
| `alternateHosts` | Autres domaines acceptés à la saisie (`x.com` pour Twitter)            |

On ne stocke que l'**identifiant**, et l'URL est reconstruite localement avec `profileUrl(handle)`. Un pair ne peut
donc pas glisser un lien vers un site piégé : au pire, il donne l'identifiant de quelqu'un d'autre. C'est aussi plus
léger qu'une URL complète.

`normalizeHandle(input)` accepte ce que l'utilisateur tape ou colle : `@nom`, `nom`, ou l'URL complète du profil. Une
URL n'est acceptée que si elle pointe vers **ce** réseau et suit le chemin du modèle (`linkedin.com/in/nom` oui,
`linkedin.com/company/nom` non). `fromValue` rend `null` pour un réseau inconnu : le lien est ignoré plutôt que de
faire échouer la lecture.

LinkedIn est proposé dans la liste, mais l'écran de profil refuse toujours de l'ajouter. C'est une blague assumée.

## L'extension

[`signature.extension.dart`](../../lib/infra/resources/signature/signature/signature.extension.dart) :
`SocialNetworkX.displayName` donne le nom affiché d'un réseau (`Ko-fi`, `GitHub`). Ce sont des noms de marque,
identiques dans toutes les langues : ils ne passent pas par les fichiers de traduction.

## Les constantes

[`signature.config.dart`](../../lib/infra/resources/signature/signature/signature.config.dart).

| Constante                       | Valeur        | Sens                                                       |
| ------------------------------- | ------------- | ---------------------------------------------------------- |
| `defaultSignatureAvatarText`    | `(◕‿◕)`       | Bedbug d'une signature qui n'en a pas choisi               |
| `defaultSignatureAvatarFrames`  | une frame     | Ce même bedbug, fixe                                       |
| `maxAvatarFrames`               | 6             | Assez pour un clin d'œil ou un pas de danse                |
| `minAvatarFrameSpeed`           | 0,25          | Strictement positif : 0 figerait le bedbug pour toujours   |
| `maxAvatarFrameSpeed`           | 4             | Au-delà, on ne distingue plus le mouvement                 |
| `defaultAvatarFrameSpeed`       | 1             | Vitesse normale                                            |
| `minGhostSpeed`                 | 0,25          | Strictement positif, même raison                           |
| `maxGhostSpeed`                 | 5             | Au-delà, le tremblement devient un scintillement pénible   |
| `defaultGhostSpeed`             | 1             | Vitesse normale                                            |
| `maxSignatureBioLength`         | 250           | La présentation voyage avec la signature                   |
| `minPseudoLength`, `maxPseudoLength` | 3, 24    | Bornes du pseudo                                           |
| `pseudoAllowedCharacter`        | `[A-Za-z-]`   | Caractère autorisé, pour filtrer la saisie                 |
| `anonymousSignatureId`          | `anonymous`   | `id` des contenus anonymes                                 |
| `localSignatureId`              | `local`       | `id` de la signature de l'utilisateur et de ses contenus   |
| `anonymousSignature`            | `s/anonyme`, `(⌐■_■)` | Signature anonyme, la même pour tout le monde      |
| `signaturePrefix`               | `s/`          | Préfixe affiché, à la manière du `u/` de Reddit            |

Les bornes de vitesse servent aussi aux réactions, qui ont leur propre bedbug.

## Liens avec les autres données

```mermaid
erDiagram
    SIGNATURE |o..o{ CONTENT : "signatureId"
    SIGNATURE |o..o{ REACTION : "authorId"
    SIGNATURE |o..o{ COMMENT : "signatureId"
```

Aucune clé étrangère : un contenu peut porter `anonymous`, qui n'est pas en base, ou une signature que le téléphone
n'a pas gardée. La
signature d'un contenu est jointe par le repository dans `ContentDetailed.signature`, `null` si elle est inconnue (voir
[01-content-contenus.md](01-content-contenus.md)).
