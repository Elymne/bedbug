# Vu et déjà vu

L'app garde deux traces qui se ressemblent mais répondent à deux besoins sans rapport. Les confondre est l'erreur
classique : ce document les met côte à côte.

| Entité          | Question                                         | Qui l'écrit                          | Survit au contenu ? |
| --------------- | ------------------------------------------------ | ------------------------------------ | ------------------- |
| `ViewedContent` | L'**utilisateur** a-t-il eu ce contenu à l'écran ? | le fil, à chaque défilement          | non (cascade)       |
| `SeenContent`   | Le **téléphone** a-t-il déjà eu ce contenu ?      | l'import d'un échange, la suppression | oui (pas de clé)    |

Les deux étendent `Entity` sans ajouter de champ : `id` est l'identifiant du contenu, `createdAt` le moment de la
trace.

```mermaid
erDiagram
    CONTENT ||--o| VIEWED_CONTENT : "id, ON DELETE CASCADE"
    CONTENT |o..o| SEEN_CONTENT : "même id, sans clé étrangère"
```

## `ViewedContent` : ce que l'utilisateur a vu

Fichier : [`viewed_content.entity.dart`](../../lib/infra/resources/content/viewed_content/viewed_content.entity.dart).

Le fil d'accueil met en avant ce que l'utilisateur n'a pas encore vu. Il faut donc se souvenir de ce qui a déjà défilé
sous ses yeux. `MarkContentViewedUsecase` écrit la trace, et le repository des contenus la joint pour remplir
`ContentDetailed.isViewed` (voir [01-content-contenus.md](01-content-contenus.md)).

Pourquoi une entité à part plutôt qu'un booléen dans le contenu ? Marquer un contenu comme vu arrive à chaque
défilement : réécrire le contenu entier (avec son dessin) à chaque fois serait coûteux.

Quand le contenu disparaît, sa trace de vue n'a plus de sens : elle part avec lui (`ON DELETE CASCADE`).

## `SeenContent` : ce que le téléphone a déjà eu

Fichier : [`seen_content.entity.dart`](../../lib/infra/resources/content/seen_content/seen_content.entity.dart).

Un contenu supprimé, par l'utilisateur ou par le nettoyage du stockage, disparaît de la base. Sans trace, le prochain
pair qui le propose le ferait retélécharger, puis le nettoyage le supprimerait encore : une boucle sans fin. La trace
dit « ce contenu est déjà passé par ici, ne le redemande pas ».

Elle est écrite :

- à la réception d'un contenu, par l'import d'un échange ;
- à la suppression d'un contenu, par `DeleteContentsService`.

C'est pour ça qu'elle n'a **pas de clé étrangère** : elle doit survivre au contenu. Une donnée qui doit survivre à son
parent n'a pas de clé étrangère (règle de [../../CLAUDE.md](../../CLAUDE.md)).

### Combien de temps

Une trace est oubliée après `seenContentRetention` (30 jours, dans
[`import_exchange_bundle.config.dart`](../../lib/logic/usecases/exchange/import_exchange_bundle/import_exchange_bundle.config.dart)).
Au-delà, le contenu a presque fini de circuler, puisque sa priorité de diffusion s'effondre en quelques jours : le
risque de le recevoir à nouveau est faible, et la table ne grossit pas indéfiniment. L'index sur `created_at` sert à
cet oubli.

Le rôle de ces traces dans le choix de ce qu'on demande à un pair est raconté dans
[../exchange/05-contenus.md](../exchange/05-contenus.md).
