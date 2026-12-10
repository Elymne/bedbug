# Entités et value objects

Ce dossier décrit les données que BedBug manipule : ce qu'elles représentent, pourquoi elles ont cette forme, et
comment elles se tiennent entre elles. Il ne décrit pas comment on les lit ou les écrit en base : c'est le rôle des
repositories ([../repositories/](../repositories/)).

Les règles de rangement des fichiers (un dossier par ressource, suffixes `.entity.dart`, `.value_object.dart`…) sont
dans [../../CLAUDE.md](../../CLAUDE.md) : ce document ne les répète pas.

| Scope            | Question                                                           | Document                                                     |
| ---------------- | ------------------------------------------------------------------ | ------------------------------------------------------------ |
| content          | Qu'est-ce qu'un contenu, et comment est-il classé ?                | [01-content-contenus.md](01-content-contenus.md)             |
| content          | Comment un dessin est-il décrit sans être une image ?              | [02-content-dessins.md](02-content-dessins.md)               |
| content          | Comment réagit-on à un contenu, et pourquoi est-ce plafonné ?      | [03-content-reactions.md](03-content-reactions.md)           |
| content          | Comment l'app se souvient-elle de ce qu'elle a vu ou reçu ?        | [04-content-traces.md](04-content-traces.md)                 |
| content          | Combien garder, et quels domaines accepter ?                       | [05-content-reglages.md](05-content-reglages.md)             |
| signature        | Qui a écrit ça ? (Réponse : personne ne le sait vraiment)          | [06-signature.md](06-signature.md)                           |
| url              | Comment être sûr qu'une adresse va là où elle prétend aller ?      | [07-url.md](07-url.md)                                       |
| settings         | Quels réglages personnels l'app garde-t-elle ?                     | [08-settings.md](08-settings.md)                             |
| image_host       | Comment publier une photo sans que l'app ne la stocke ?            | [09-image-host.md](09-image-host.md)                         |
| exchange         | Que garde-t-on d'une rencontre avec un pair ?                      | [10-exchange.md](10-exchange.md)                             |
| error_log        | Comment comprendre une erreur après coup ?                         | [11-error-log.md](11-error-log.md)                           |

Le scope `content` regroupe sept ressources : il est découpé en cinq documents pour rester lisible.

## Le contexte qui explique presque tout

BedBug n'a pas de serveur. Les contenus passent de téléphone en téléphone (voir [../exchange/](../exchange/)). Deux
conséquences façonnent tout le modèle :

1. **Tout ce qui vient d'un pair est falsifiable.** Un pair peut mentir sur la taille d'un contenu, son nombre de
   rebonds, sa date, son auteur. D'où les nombreuses règles statiques `isValid…` et les plafonds (`max…`), appliqués à
   la saisie **et** à la réception.
2. **Chaque octet voyage en Bluetooth.** Les entités restent légères : un média n'est qu'une adresse, un dessin n'est
   qu'une liste de traits, une police n'est qu'un numéro.

## Entity, ValueObject, Detailed, Summary

Quatre formes de données, pour quatre besoins différents.

| Forme          | Exemple                         | Identité ? | Écrite en base ? | Pourquoi                                              |
| -------------- | ------------------------------- | ---------- | ---------------- | ----------------------------------------------------- |
| `Entity`       | `Content`, `Reaction`           | oui (`id`) | oui              | On la retrouve et la modifie dans le temps            |
| `ValueObject`  | `Storage`, `Drawing`            | non        | parfois          | Seules ses valeurs comptent, on la remplace en entier |
| `…Detailed`    | `ContentDetailed`               | celle de son contenu | jamais  | Une liste a besoin du contenu **et** de ce qui l'entoure |
| `…Summary`     | `ContentSummary`                | non        | jamais           | Un calcul n'a besoin que de quelques colonnes         |

### Entity : une chose qu'on suit

Une entité étend [`Entity`](../../lib/core/domain/entity.dart) : elle a un `id`, un `createdAt` et un `updatedAt`. On
la retrouve par son `id` même quand ses valeurs changent. Un contenu reçu deux fois par deux chemins différents est
reconnu comme le même, parce qu'il a le même `id`.

### ValueObject : une valeur qu'on remplace

Un value object étend [`ValueObject`](../../lib/core/domain/value_object.dart) : pas d'identité, l'égalité porte sur
les valeurs. Deux `Storage` avec la même limite et la même stratégie sont interchangeables. On s'en sert :

- pour un réglage unique, toujours remplacé en bloc (`Storage`, `TrustSettings`, `UserSettings`, `ImageHostAccount`) ;
- pour une valeur riche qui vit dans une entité (`Drawing` dans `DrawingContent`) ;
- pour une valeur vérifiée (`SafeUrl`).

Une petite valeur qui n'existe que comme morceau d'une autre (`DrawingPoint`, `UrlTrustPolicy`, `DomainRule`) reste
dans le fichier de son propriétaire et n'étend pas `ValueObject`.

### Detailed : le contenu et ce qui l'entoure

Le fil d'accueil affiche, pour chaque contenu, son auteur, son nombre de réactions et s'il a déjà été vu. Lire ces
informations contenu par contenu ferait une requête par ligne. Le repository les assemble donc **en une jointure** et
rend un `ContentDetailed`. C'est une vue en lecture seule : personne ne l'écrit en base.

### Summary : juste ce qu'il faut

Recalculer les scores de toute la base n'a besoin que de l'origine, de l'âge, des rebonds et des scores actuels. Lire
chaque contenu en entier (corps, dessin) serait du gaspillage. Le repository ne lit que ces colonnes et rend un
`ContentScoreSummary`. Même idée pour `ContentSummary` (offre d'échange) et `ContentUrlSummary` (confiance des
domaines).

### Les règles vivent sur la classe, en statique

Une règle sur une seule donnée est une méthode statique de sa classe : `Signature.isValidPseudo(pseudo)`,
`Reaction.isValidBubble(text)`, `Drawing.isValid(drawing)`. Elle prend la valeur brute plutôt que l'objet : un
formulaire peut ainsi vérifier un champ avant que l'objet n'existe, et le use case d'import applique **la même règle**
à ce qu'il reçoit d'un pair. Une seule règle, trois endroits (formulaire, enregistrement, réception).

## Le modèle de données complet

Les tables SQLite et leurs liens. Une ligne pleine est une clé étrangère réelle (`ON DELETE CASCADE`) ; une ligne
pointillée est un simple identifiant, sans contrainte en base.

```mermaid
erDiagram
    CONTENT ||--o{ REACTION : "contentId, cascade"
    CONTENT ||--o{ COMMENT : "contentId, cascade"
    CONTENT ||--o| VIEWED_CONTENT : "id, cascade"
    CONTENT |o..o| SEEN_CONTENT : "même id, sans clé"
    SIGNATURE |o..o{ CONTENT : "signatureId"
    SIGNATURE |o..o{ REACTION : "authorId"
    SIGNATURE |o..o{ COMMENT : "signatureId"
    CONTENT |o..o{ UPLOADED_IMAGE : "contentId, null avant publication"
    IMAGE_HOST_ACCOUNT ||..o{ UPLOADED_IMAGE : "kind"

    CONTENT {
        string id PK
        int type "ContentType"
        int origin "ContentOrigin"
        string signatureId
        string flair
        int bounce
        int sizeInBytes
        double broadcastScore
        double survivalScore
        double displayScore
        blob drawing "DrawingContent seulement"
    }
    REACTION {
        string id PK
        string contentId FK
        string authorId
        string bubbleText
    }
    COMMENT {
        string id PK
        string contentId FK
        string signatureId
        string body
    }
    VIEWED_CONTENT {
        string id PK "id du contenu"
        datetime createdAt "vu le"
    }
    SEEN_CONTENT {
        string id PK "id du contenu"
        datetime createdAt "reçu ou supprimé le"
    }
    SIGNATURE {
        string id PK "local, peer-..."
        string pseudo
    }
    UPLOADED_IMAGE {
        string id PK
        string url
        string deleteHandle "secret"
        string contentId
    }
    IMAGE_HOST_ACCOUNT {
        int kind "un compte par hébergeur"
        string accessToken "secret"
    }
```

Les données isolées, sans lien avec les autres :

```mermaid
erDiagram
    STORAGE {
        int maxSizeInBytes "ligne unique"
    }
    TRUST_SETTINGS {
        list mediaPolicy "ligne unique"
    }
    USER_SETTINGS {
        bool isExchangeEnabled "ligne unique"
    }
    DRAWING_DRAFT {
        blob drawing "ligne unique"
    }
    EXCHANGE_LOG {
        string peerAddress
    }
    ERROR_LOG {
        string source
    }
```

Quelques remarques sur ce schéma :

- **Pas de clé étrangère vers `SIGNATURE`.** Un contenu anonyme porte `anonymous`, qui n'existe pas en base, et la
  signature d'un auteur peut ne jamais arriver. L'affichage retombe alors sur la signature anonyme.
- **`SEEN_CONTENT` n'a pas de clé étrangère** : sa raison d'être est justement de survivre à la suppression du contenu.
- **`IMAGE_HOST_ACCOUNT` n'est pas dans SQLite** mais dans le stockage sécurisé du téléphone (il contient un jeton).
- **`DRAWING_DRAFT`** contient un `Drawing`, le même value object que celui d'un `DrawingContent`.

## La vue d'ensemble en classes

```mermaid
classDiagram
    class Entity {
        <<abstract>>
        id
        createdAt
        updatedAt
    }
    class ValueObject {
        <<abstract>>
    }
    Entity <|-- Content
    Entity <|-- Reaction
    Entity <|-- Comment
    Entity <|-- SeenContent
    Entity <|-- ViewedContent
    Entity <|-- Signature
    Entity <|-- UploadedImage
    Entity <|-- ExchangeLog
    Entity <|-- ErrorLog
    Entity <|-- Keychain
    Content <|-- TextContent
    Content <|-- LinkContent
    Content <|-- MediaContent
    Content <|-- DrawingContent
    ValueObject <|-- Drawing
    ValueObject <|-- Storage
    ValueObject <|-- TrustSettings
    ValueObject <|-- UserSettings
    ValueObject <|-- SafeUrl
    ValueObject <|-- ImageHostAccount
    DrawingContent *-- Drawing
    MediaContent *-- ContentMedia
    TrustSettings *-- UrlTrustPolicy
    UrlTrustPolicy *-- DomainRule
    ContentDetailed o-- Content
    ContentDetailed o-- Signature
```

## Où est le code

```text
lib/core/domain/                   Entity, ValueObject
lib/infra/resources/content/       contenus, dessins, réactions, commentaires, traces, stockage, confiance
lib/infra/resources/signature/     signatures
lib/infra/resources/url/           SafeUrl
lib/infra/resources/settings/      réglages utilisateur, marque d'installation
lib/infra/resources/image_host/    comptes d'hébergeur, images envoyées
lib/infra/resources/exchange/      journal des échanges, portefeuilles de clés
lib/infra/resources/error_log/     journal des erreurs
```

Les value objects propres à une source externe (ce qu'un gateway lit ou écrit, comme `ExchangeBundle`) ne sont pas
décrits ici mais avec leur gateway : voir [../exchange/](../exchange/) et [../architecture/](../architecture/).

## Vocabulaire

| Mot            | Sens                                                                                     |
| -------------- | ---------------------------------------------------------------------------------------- |
| Contenu        | Ce qu'un utilisateur publie : texte, lien, médias ou dessin                              |
| Flair          | Étiquette libre d'un contenu, affichée `f/france`                                        |
| Tag            | Étiquette choisie dans un catalogue fermé (Info, Alerte…)                                |
| Signature      | Pseudo et style d'un auteur, affiché `s/pseudo`. Pas une identité                        |
| Bedbug         | Petite icône en texte (kaomoji) d'une signature ou d'une réaction, parfois animée        |
| Frame          | Une image du bedbug animé : ses frames défilent tour à tour                              |
| Effet ghost    | Tremblement coloré appliqué au bedbug                                                    |
| Rebond         | Un passage d'un téléphone à un autre (`bounce`)                                          |
| Origine        | D'où vient le contenu pour ce téléphone (`ContentOrigin`), qui fixe ses demi-vies        |
| Score          | Nombre entre 0 et 1 qui décroît avec l'âge : diffusion, survie, affichage                |
| Poids          | Taille d'un contenu en octets, toujours recalculée localement                            |
| Déjà vu        | Contenu reçu ou supprimé, mémorisé pour ne pas le retélécharger                          |
| Vu             | Contenu passé à l'écran de l'utilisateur                                                 |
