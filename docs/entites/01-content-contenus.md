# Les contenus

Un contenu, c'est ce qu'un utilisateur publie et ce qui voyage de téléphone en téléphone. Tout le reste du modèle
tourne autour : les réactions s'y accrochent, les scores le classent, le stockage le garde ou le supprime.

Code : [`lib/infra/resources/content/content/`](../../lib/infra/resources/content/content/). Lecture et écriture :
[../repositories/](../repositories/).

## La hiérarchie

`Content` est abstrait. Il porte tout ce qui est commun (auteur, scores, flair, tags), et chaque sous-type ajoute ce
qui lui est propre.

```mermaid
classDiagram
    class Content {
        <<abstract>>
        signatureId
        origin : ContentOrigin
        broadcastScore
        survivalScore
        displayScore
        bounce
        sizeInBytes
        flair
        tags : List~Tag~
        isOwned
        copyWithScores()
        copyWithSizeInBytes()
        copyWithReception()
        sizeInBytesOf(content)$
    }
    class TextContent {
        title
        body
    }
    class LinkContent {
        title
        body?
        url
        ogImageUrl?
        ogTitle?
        ogDescription?
    }
    class MediaContent {
        title
        body?
        media : List~ContentMedia~
    }
    class DrawingContent {
        title
        drawing : Drawing
    }
    class ContentMedia {
        url
        kind : MediaKind
        kindOf(url)$
        fromUrl(url)$
    }
    Content <|-- TextContent
    Content <|-- LinkContent
    Content <|-- MediaContent
    Content <|-- DrawingContent
    MediaContent *-- ContentMedia
    DrawingContent *-- Drawing
```

En base, tous les sous-types partagent une seule table `contents`, avec une colonne `type` (voir `ContentType`
ci-dessous) : une colonne est vide quand le sous-type ne l'utilise pas.

## `Content`

Fichier : [`content.entity.dart`](../../lib/infra/resources/content/content/content.entity.dart).

| Champ            | Type            | Sens                                                                             |
| ---------------- | --------------- | -------------------------------------------------------------------------------- |
| `id`             | `String`        | Identifiant, le même sur tous les téléphones : c'est lui qui évite les doublons  |
| `createdAt`      | `DateTime`      | Date de création par l'auteur, point de départ de la décroissance des scores     |
| `signatureId`    | `String`        | Auteur : `local`, `anonymous` ou `peer-<empreinte>` (voir [06-signature.md](06-signature.md)) |
| `origin`         | `ContentOrigin` | D'où vient le contenu **pour ce téléphone**                                      |
| `broadcastScore` | `double`        | Priorité à l'envoi vers un pair                                                  |
| `survivalScore`  | `double`        | Résistance au nettoyage du stockage                                              |
| `displayScore`   | `double`        | Place dans le fil d'accueil                                                      |
| `bounce`         | `int`           | Nombre de rebonds de téléphone en téléphone                                      |
| `sizeInBytes`    | `int`           | Poids, recalculé localement                                                      |
| `flair`          | `String`        | Étiquette libre, obligatoire, stockée sans préfixe (`france`)                    |
| `tags`           | `List<Tag>`     | Étiquettes du catalogue fermé                                                    |

### Les trois scores

Chaque contenu porte trois scores, entre 0 et 1, qui répondent à trois questions différentes :

| Score            | Question                                       | Utilisé par                                          |
| ---------------- | ---------------------------------------------- | ---------------------------------------------------- |
| `broadcastScore` | Est-ce que je le propose en priorité à un pair ? | l'offre d'échange (les plus hauts d'abord)          |
| `survivalScore`  | Est-ce que je le garde si la place manque ?    | le nettoyage du stockage (les plus bas partent)      |
| `displayScore`   | Est-ce que je le montre en haut du fil ?       | le fil d'accueil                                     |

Les trois décroissent avec l'âge, par demi-vie : un contenu de l'âge de sa demi-vie vaut 0,5, deux demi-vies 0,25.
La demi-vie dépend de l'`origin` (tableau plus bas). Les rebonds jouent un peu, plafonnés à 10 et pesant au plus 0,2 :
ils freinent la diffusion d'un contenu qui a déjà beaucoup circulé, et aident un peu sa survie et son affichage.
`bounce` reste un petit facteur parce qu'un pair peut le falsifier.

Pourquoi stocker les scores au lieu de les calculer à la lecture ? Parce que le tri se fait en SQL (index sur chaque
score) : il faut une colonne à trier. Les use cases `RecalculateBroadcastScoresUsecase`,
`RecalculateSurvivalScoresUsecase` et `RecalculateDisplayScoresUsecase` les remettent à jour régulièrement (voir
[../usecases/](../usecases/)). Les contenus de l'utilisateur (`owned`) restent fixés à 1.

### Le poids

`sizeInBytes` n'est jamais cru tel quel : un pair pourrait annoncer 10 octets pour un contenu de 10 Mo et passer sous
les limites de stockage. La méthode statique `Content.sizeInBytesOf(content)` recalcule le poids depuis les données :

- texte, lien, média : la somme des octets UTF-8 des champs texte (un média ne pèse que son adresse) ;
- dessin : le titre, plus une borne haute du dessin (4 octets par couleur, 12 par opération, 4 par point).

Le use case de sauvegarde et celui d'import l'appliquent avec `copyWithSizeInBytes`.

### Les trois `copyWith…`

Une entité est immuable. Mais un use case qui recalcule les scores manipule des `Content`, sans savoir s'il tient un
texte ou un dessin. Chaque sous-type implémente donc trois copies qui **gardent le type concret** :

| Méthode               | Qui l'appelle        | Ce qui change                                         |
| --------------------- | -------------------- | ----------------------------------------------------- |
| `copyWithScores`      | recalcul des scores  | un ou plusieurs des trois scores                      |
| `copyWithSizeInBytes` | sauvegarde, import   | le poids réel                                         |
| `copyWithReception`   | import d'un pair     | auteur local, rebond + 1, dates bornées, flair normalisé |

`copyWithReception` existe parce qu'un contenu reçu ne transporte pas d'auteur (il est déduit de la signature jointe),
et que ses dates, ses rebonds et son flair viennent d'un pair qui peut mentir : l'import les recalcule ou les borne.

### `isOwned`

Indique si le contenu a été écrit sur ce téléphone. Il s'appuie sur `origin` et pas sur `signatureId` : un contenu
publié en anonyme porte `anonymous`, mais reste le nôtre. Et comme chaque téléphone attribue sa propre origine à ce
qu'il reçoit, personne ne peut se faire passer pour l'auteur.

## Les sous-types

| Classe           | Fichier                                                                                       | Besoin                                                     |
| ---------------- | --------------------------------------------------------------------------------------------- | ---------------------------------------------------------- |
| `TextContent`    | [`text_content.entity.dart`](../../lib/infra/resources/content/content/text_content.entity.dart)       | Un titre et un corps                                       |
| `LinkContent`    | [`link_content.entity.dart`](../../lib/infra/resources/content/content/link_content.entity.dart)       | Partager une page, avec son aperçu Open Graph              |
| `MediaContent`   | [`media_content.entity.dart`](../../lib/infra/resources/content/content/media_content.entity.dart)     | Une à dix images, gifs ou vidéos hébergés ailleurs         |
| `DrawingContent` | [`drawing_content.entity.dart`](../../lib/infra/resources/content/content/drawing_content.entity.dart) | Un dessin fait dans l'app (voir [02-content-dessins.md](02-content-dessins.md)) |

### `LinkContent`

| Champ           | Type      | Sens                                                       |
| --------------- | --------- | ---------------------------------------------------------- |
| `title`         | `String`  | Titre saisi par l'auteur                                   |
| `body`          | `String?` | Description facultative                                    |
| `url`           | `String`  | Page partagée                                              |
| `ogImageUrl`    | `String?` | Image d'aperçu, lue sur la page à la création              |
| `ogTitle`       | `String?` | Titre de la page                                           |
| `ogDescription` | `String?` | Description de la page                                     |

Les champs `og…` sont lus une fois, chez l'auteur, et voyagent avec le contenu : le téléphone qui le reçoit n'a pas à
contacter la page pour afficher l'aperçu.

### `MediaContent` et `ContentMedia`

| Champ   | Type                 | Sens                                                  |
| ------- | -------------------- | ----------------------------------------------------- |
| `title` | `String`             | Titre                                                 |
| `body`  | `String?`            | Description facultative                               |
| `media` | `List<ContentMedia>` | Médias dans l'ordre d'affichage, de 1 à `maxMediaPerContent` |

Un `MediaContent` ne transporte **que les adresses** des médias, jamais les fichiers. Deux raisons : un fichier serait
bien trop lourd en Bluetooth, et laisser n'importe qui diffuser n'importe quelle image serait dangereux. L'adresse est
gardée telle que saisie, puis vérifiée à chaque affichage contre les listes de domaines de celui qui la reçoit (voir
[05-content-reglages.md](05-content-reglages.md)).

`ContentMedia` est un morceau de `MediaContent` : il vit dans le même fichier.

| Champ  | Type        | Sens                                          |
| ------ | ----------- | --------------------------------------------- |
| `url`  | `String`    | Adresse du média                              |
| `kind` | `MediaKind` | `image`, `gif` ou `video` : le lecteur à utiliser |

`ContentMedia.kindOf(url)` déduit la nature de l'extension (`.mp4`, `.webm`, `.mov`, `.m4v` → vidéo, `.gif` → gif,
sinon image). Les hébergeurs servent leurs fichiers sous leur vraie extension : pas besoin de télécharger le fichier
pour choisir le lecteur. `ContentMedia.fromUrl(url)` construit le média avec cette nature.

## Les enums

### `ContentType`

[`content_type.enum.dart`](../../lib/infra/resources/content/content/content_type.enum.dart). Le discriminant stocké
en base et envoyé aux pairs pour savoir quel sous-type reconstruire.

| Valeur    | Entier | Sous-type        |
| --------- | ------ | ---------------- |
| `text`    | 0      | `TextContent`    |
| `media`   | 1      | `MediaContent` (reprend l'entier de l'ancien type image) |
| `link`    | 2      | `LinkContent`    |
| `drawing` | 3      | `DrawingContent` |

Comme tous les enums persistés du projet, chaque valeur porte un entier `value` **stable** : on peut réordonner les
déclarations sans casser la base ni les échanges avec une autre version de l'app.

### `ContentOrigin`

[`content_origin.enum.dart`](../../lib/infra/resources/content/content/content_origin.enum.dart). D'où vient le
contenu pour ce téléphone. Chaque valeur porte ses trois demi-vies, en jours :

| Valeur       | Entier | Survie | Diffusion | Affichage | Sens                                    |
| ------------ | ------ | ------ | --------- | --------- | --------------------------------------- |
| `public`     | 0      | 7      | 2         | 3         | Reçu d'un pair                          |
| `subscribed` | 1      | 21     | 5         | 7         | Venu d'un sub auquel on est abonné      |
| `favorited`  | 2      | 90     | 14        | 30        | Mis en favori                           |
| `owned`      | 3      | ∞      | ∞         | ∞         | Écrit par l'utilisateur                 |

Pourquoi des demi-vies si différentes ? La **diffusion** suit une fenêtre de propagation : un contenu se diffuse tant
qu'il est « chaud », quelques jours. La **survie** suit une valeur perçue qui s'érode bien plus lentement.
L'**affichage** est entre les deux : le fil reste dominé par la fraîcheur, sans faire disparaître trop vite un favori.

Aujourd'hui, seuls `public` (contenu reçu) et `owned` (contenu écrit) sont attribués par le code : `subscribed` et
`favorited` préparent des fonctions à venir.

### `Tag` et `TagColor`

[`tag.enum.dart`](../../lib/infra/resources/content/content/tag.enum.dart),
[`tag_color.enum.dart`](../../lib/infra/resources/content/content/tag_color.enum.dart).

Un tag est choisi dans un **catalogue fermé**, codé en dur. Un contenu reçu d'un pair ne peut donc référencer qu'un
tag connu et affichable. Chaque tag a un entier stable, un libellé et une ou plusieurs couleurs (`TagColor`).

| Tags                                                                                     | Couleur   | Rôle                        |
| ---------------------------------------------------------------------------------------- | --------- | --------------------------- |
| `info`, `alert`, `question`, `spoiler`                                                   | `blue`, `red`, `purple`, `orange` | Signaler quelque chose |
| `news`, `politics`, `tech`, `science`, `gaming`, `music`, `movies`, `sport`, `humor`, `art`, `food`, `travel` | `neutral` | Catégorie, discrète |

`TagColor` est une clé sémantique, pas une couleur : c'est la couche application qui la traduit en `AppColors`. Le
domaine ne dépend ainsi d'aucune palette.

Pour ajouter un tag : prendre le prochain entier libre, ne jamais en réutiliser un. L'entier part en base et chez les
pairs.

### Flair et tags : deux étiquettes, deux besoins

| | Flair | Tags |
| --- | --- | --- |
| Saisie | Texte libre | Choix dans une liste |
| Nombre | Exactement un | Zéro ou plusieurs |
| Affichage | `f/france` | Pastille colorée |
| Sert à | Rattacher à un thème ou un lieu, sans structure préalable | Signaler la nature du contenu |

### `MediaFileFormat`

[`media_file_format.enum.dart`](../../lib/infra/resources/content/content/media_file_format.enum.dart). Le format
**réel** d'un fichier média : `jpeg`, `png`, `gif`, `webp`, `mp4`, `quickTime`, `webm`, chacun avec son extension et
`isVideo`.

`MediaFileFormat.detect(bytes)` lit les premiers octets du fichier (sa « signature magique »). L'extension d'une
adresse et le type annoncé par un serveur sont choisis par celui qui héberge le fichier : un `.jpg` peut contenir une
page web. Avant d'écrire un fichier téléchargé dans la galerie, ou d'envoyer une photo chez un hébergeur, l'app vérifie
donc ce qu'il contient vraiment. Les images HEIF et AVIF, qui partagent le conteneur des vidéos MP4, sont refusées.

## Les vues en lecture seule

```mermaid
classDiagram
    class ContentDetailed {
        content : Content
        signature : Signature?
        reactionCount
        isViewed
        appendPage(displayed, page)$
        copyWith(reactionCount)
    }
    class ContentSummary {
        contentId
        sizeInBytes
        reactionCount
        latestReactionAt?
    }
    class ContentScoreSummary {
        contentId
        origin
        createdAt
        bounce
        broadcastScore
        survivalScore
        displayScore
    }
    class ContentUrlSummary {
        contentId
        mediaUrls
        linkUrls
    }
```

### `ContentDetailed`

[`content.entity.detailed.dart`](../../lib/infra/resources/content/content/content.entity.detailed.dart). Un contenu
avec ce qu'une liste affiche autour de lui. Utilisé par le fil d'accueil, la recherche, les contenus par flair ou par
signature, et le lot envoyé à un pair.

| Champ           | Type         | Sens                                                                  |
| --------------- | ------------ | --------------------------------------------------------------------- |
| `content`       | `Content`    | Le contenu                                                            |
| `signature`     | `Signature?` | Son auteur, `null` pour un anonyme ou une signature inconnue           |
| `reactionCount` | `int`        | Nombre de réactions stockées                                          |
| `isViewed`      | `bool`       | Déjà passé à l'écran (voir [04-content-traces.md](04-content-traces.md)) |

Dans le fil d'accueil, `isViewed` ne compte que les vues **antérieures au début de la session de lecture** : un
contenu vu pendant qu'on défile garde sa place jusqu'au rechargement, au lieu de sauter sous le doigt.

`ContentDetailed.appendPage(displayed, page)` ajoute une page à une liste déjà affichée en écartant les doublons. Les
scores bougent pendant qu'on défile : un contenu déjà affiché peut réapparaître dans une page suivante, il garde alors
sa première place.

`copyWith(reactionCount:)` permet à une liste affichée de refléter une réaction ajoutée, sans tout relire.

### `ContentSummary`

[`content.entity.summary.dart`](../../lib/infra/resources/content/content/content.entity.summary.dart). Le poids et
l'état des réactions d'un contenu, sans le contenu. L'offre d'échange et le choix de ce qu'on demande à un pair ne
regardent que ces chiffres, pour des dizaines de contenus à la fois. `latestReactionAt` permet de repérer qu'un pair a
des réactions plus récentes sur un contenu qu'on a déjà (voir [../exchange/05-contenus.md](../exchange/05-contenus.md)).

### `ContentScoreSummary`

[`content_score.entity.summary.dart`](../../lib/infra/resources/content/content/content_score.entity.summary.dart).
Juste ce dont dépendent les scores : origine, date, rebonds, et les trois scores actuels (pour n'écrire que ceux qui
changent). Le recalcul tourne souvent, sur toute la base : relire les corps et les dessins à chaque fois coûterait
cher.

### `ContentUrlSummary`

[`content_url.entity.summary.dart`](../../lib/infra/resources/content/content/content_url.entity.summary.dart). Les
adresses d'un contenu, rangées en `mediaUrls` et `linkUrls`. Quand l'utilisateur modifie ses listes de domaines,
`DeleteUntrustedContentsUsecase` confronte tous les contenus reçus aux nouvelles listes : il n'a besoin que des
adresses.

## Les extensions

[`content.extension.dart`](../../lib/infra/resources/content/content/content.extension.dart).

| Extension               | Sur       | Donne                                       | Pourquoi                                                    |
| ----------------------- | --------- | ------------------------------------------- | ----------------------------------------------------------- |
| `ContentTitleExtension` | `Content` | `title`                                     | Tous les sous-types actuels ont un titre, pas `Content` lui-même |
| `ContentUrlsExtension`  | `Content` | `mediaUrls`, `linkUrls`                     | Dire quelles adresses confronter à quelle liste de domaines |
| `FlairExtension`        | `String`  | `toFlair()`                                 | Une seule forme canonique pour un flair                     |

`mediaUrls` ne contient pas l'image d'aperçu d'un `LinkContent` : c'est une décoration, simplement omise si son
domaine n'est pas accepté, alors qu'un média refusé fait disparaître le contenu.

`toFlair()` enlève les espaces, le préfixe `f/` ou `/` (même répété), puis passe en minuscules :

```dart
'  f/France '.toFlair(); // 'france'
'//france'.toFlair();    // 'france'
'f/'.toFlair();          // null : il ne reste rien
```

Sans elle, `f/France`, `/france` et `france` seraient trois flairs distincts, diffusés comme tels. Le formulaire de
création l'applique, et l'import aussi, avec la limite `maxFlairLength`.

## Les constantes

[`content.config.dart`](../../lib/infra/resources/content/content/content.config.dart).

| Constante            | Valeur | Sens                                                                 |
| -------------------- | ------ | -------------------------------------------------------------------- |
| `maxFlairLength`     | 32     | Longueur maximale d'un flair, à la saisie comme à la réception       |
| `maxMediaPerContent` | 10     | Nombre maximal de médias dans un `MediaContent`                      |
| `flairPrefix`        | `f/`   | Préfixe affiché devant un flair, à la manière du `r/` de Reddit      |
| `contentPageSize`    | 30     | Contenus lus par page dans les listes qui défilent                   |

## Liens avec les autres données

- **Signature** : `signatureId` désigne l'auteur, sans clé étrangère. Voir [06-signature.md](06-signature.md).
- **Réactions et commentaires** : rattachés par `contentId`, supprimés avec le contenu. Voir
  [03-content-reactions.md](03-content-reactions.md).
- **Vu / déjà vu** : deux traces distinctes, voir [04-content-traces.md](04-content-traces.md).
- **Image envoyée** : une `UploadedImage` pointe vers le contenu publié avec elle. Voir
  [09-image-host.md](09-image-host.md).
