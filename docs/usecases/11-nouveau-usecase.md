# Écrire un nouveau use case, pas à pas

Ce guide suit un exemple fictif : un use case `ArchiveOwnContentUsecase` dans le scope `content`. Il n'existe pas dans
le code ; il sert seulement à montrer l'ordre des étapes. Les règles de forme (nommage, ordre des membres, doc en
français, pas de `=>` sur les méthodes) sont dans [`../../CLAUDE.md`](../../CLAUDE.md) : ce guide ne les répète pas,
il dit **dans quel ordre** les appliquer et **pourquoi**.

## 0. Est-ce vraiment un use case ?

Pose-toi ces questions dans l'ordre :

| Question | Si oui |
| --------------------------------------------------------------------------- | ------------------------------------------------------- |
| C'est une règle pure et synchrone sur une seule ressource (valider, normaliser) ? | Une méthode statique de l'entité ou du value object |
| L'application en a besoin, et ça touche aux données ou à une source externe ? | Un use case |
| Deux use cases au moins enchaînent déjà la même suite d'opérations ? | Un service, appelé par ces use cases ([services.md](services.md)) |
| Ça ne sert qu'à un use case ? | Une méthode privée de ce use case |

Un use case n'en appelle jamais un autre. Si tu en as envie, c'est qu'il manque un service, ou que l'enchaînement
appartient au notifier (comme `StorageSectionNotifier`, qui enchaîne trois use cases).

## 1. Choisir le scope et le nom

Le scope est **métier**, pas technique : un use case du scope `trust` lit librement les contenus. Le nom est un verbe
suivi d'un complément (`DeleteOwnContent`, `GetHomeFeed`). Crée le dossier :

```text
lib/logic/usecases/content/archive_own_content/
```

## 2. Écrire la failure d'abord

Commence par lister **ce qui peut mal tourner**, du point de vue de l'écran. C'est ce qui force à penser aux règles
métier avant le code. Reprends le vocabulaire commun (`invalidData`, `storageError`, `unknown`) et ajoute les refus
métier.

```dart
/// Échecs possibles du [ArchiveOwnContentUsecase].
enum ArchiveOwnContentFailure {
  /// Aucun contenu ne porte cet identifiant.
  notFound,

  /// Le contenu n'a pas été créé sur cet appareil.
  notOwned,

  /// Erreur de la couche de stockage locale.
  storageError,

  /// Erreur inattendue.
  unknown,
}
```

Chaque valeur deviendra un cas du `switch` exhaustif du notifier, donc un message localisé.

## 3. Les params, s'il y en a

Un fichier `archive_own_content.params.dart`, une classe qui étend `Params`, des champs `final`, un constructeur
`const`. Sans entrée, pas de fichier : utilise `NoParams`.

## 4. Les constantes et le résultat, si besoin

- Une limite, un délai, un plafond que les tests ou l'écran doivent lire : `archive_own_content.config.dart`.
- Un type de retour qui n'existe que pour ce use case : `archive_own_content.result.dart`. Sinon, rends une entité
  existante, un primitif ou `void`.

## 5. Le use case

Le squelette est toujours le même. Copie celui d'un use case voisin plutôt que de partir de zéro, par exemple
[`delete_own_content.usecase.dart`](../../lib/logic/usecases/content/delete_own_content/delete_own_content.usecase.dart),
commenté dans le [README](README.md#un-exemple-réel-complet--deleteowncontentusecase).

1. Le **provider** juste avant la classe, avec `ref.read` pour chaque dépendance. Injecte aussi ce qui rend le test
   déterministe (un `Random`, comme `GetContentReactionsUsecase`).
2. Le **constructeur** court (`this._x`), puis les champs privés, `ErrorLogRepository` compris.
3. Le **commentaire de classe** explique le **besoin** : pourquoi ce use case existe, quelle règle il garantit. Pas
   « archive un contenu », mais « pourquoi on archive plutôt que supprimer ».
4. Dans `call` :
   - les **gardes** d'abord, en retours anticipés (`return const Left(...)`), jamais de `else` ;
   - les **lectures groupées** : un appel de repository par lot, jamais une boucle d'appels (N+1). S'il manque une
     méthode batch, ajoute-la au repository ;
   - les **écritures qui vont ensemble** dans une seule méthode de repository, qui les fait dans une transaction ;
   - l'**appel d'un service** suivi de la traduction de ses échecs (`fold` + `switch`).
5. Les trois étages de `catch` : `on DataException`, `on DatasourceException` (et les exceptions des gateways
   utilisés), puis le `catch` final avec `AppLogger.error` **et** `_errorLogRepository.record`.

Ne laisse jamais une exception sortir : seul `Left` ou `Right` quitte `call`.

## 6. Ce qui manque en dessous

Si le use case a besoin d'une donnée que personne ne lit encore, la méthode va dans le repository (interface et
implémentation drift), avec ses jointures, filtres et tris **en SQL**. Une lecture qui croise plusieurs tables donne
une entité `Detailed` ou `Summary`, construite par le repository. Voir [`../repositories/`](../repositories/) et
[`../entites/`](../entites/).

## 7. Le test d'intégration

Les use cases se testent sur une vraie base, en mémoire, dans `test/integration/`. Le conteneur de test remplace la
base par une base vierge :

```dart
void main() {
  late ProviderContainer container;

  setUp(() async {
    container = createTestContainer();
    await addTestContents(container, ['content', 'other-content']);
  });

  tearDown(() async {
    container.dispose();
  });

  test('une nouvelle réaction du même auteur remplace la précédente', () async {
    final saveUsecase = container.read(saveReactionUsecaseProvider);
    // ...
  });
}
```

Extrait de [`save_reaction_usecase_test.dart`](../../test/integration/save_reaction_usecase_test.dart). Les helpers
sont dans [`test/helpers/`](../../test/helpers/) : `createTestContainer`, des fabriques de contenus, et des faux
gateways (hébergeur d'images, galerie). Teste au moins chaque échec métier, et le cas nominal.

## 8. Le brancher côté application

Seule la couche `application` appelle le use case, depuis un notifier :

- `late final _archiveOwnContentUsecase = ref.read(archiveOwnContentUsecaseProvider);` ;
- un `fold` qui traduit chaque échec en message `ref.l10n` (les clés vont dans les ARB) ;
- en cas de succès, l'invalidation des notifiers dont les données ont changé (`homeFeedNotifierProvider`…).

Le détail est dans [`../vues/`](../vues/).

## 9. Mettre à jour cette documentation

Ajoute le use case au tableau de son document de scope, avec son besoin, ses params, son résultat, ses échecs, ses
dépendances et son appelant. S'il crée un service, ajoute-le à [services.md](services.md) et au schéma du
[README](README.md#vue-densemble).

## Liste de contrôle

- [ ] Le besoin est écrit dans la doc de la classe, pas une paraphrase du nom.
- [ ] La failure a un cas par refus métier, plus `storageError` et `unknown`.
- [ ] Aucune boucle d'appels de repository ; les écritures liées sont dans une seule méthode.
- [ ] Le `catch` final journalise dans la console **et** dans `ErrorLogRepository`.
- [ ] Aucun autre use case n'est appelé.
- [ ] Les constantes publiques sont dans `.config.dart`.
- [ ] Un test d'intégration couvre chaque échec métier.
- [ ] Le notifier traite chaque échec avec un message localisé.
- [ ] La doc du scope est à jour.
