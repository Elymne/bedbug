# Les notifiers globaux

Code : `lib/application/notifiers/`.

Un notifier va dans `application/notifiers/` quand **plusieurs widgets l'observent**, ou quand il porte un événement
que d'autres notifiers écoutent. Il est nommé d'après l'action ou l'état qu'il porte, pas d'après un widget. Les règles
complètes sont dans [../../CLAUDE.md](../../CLAUDE.md) ; le pourquoi est dans
[README.md](README.md#3-où-vit-un-notifier).

## Vue d'ensemble

| Notifier | Type d'état | Durée de vie | Use cases | Observé par | Écouté / lu par |
| -------- | ----------- | ------------ | --------- | ----------- | --------------- |
| `PassiveExchangeNotifier` | `bool` (échange actif) | App entière, lu dès `main` | `StartPeerLink`, `StopPeerLink`, `GetSettings`, `SaveSettings`, recalculs de scores, `EnforceStorageLimit`, `DeleteUntrustedContents`, `SaveExchangeLog` | `HomeNavBar`, `HomeEmptyFeed` | `ExchangeScene` |
| `TrustSettingsNotifier` | `TrustSettings` | App entière | `GetTrustSettings`, `SaveTrustSettings`, `ParseDomainRule`, `DeleteUntrustedContents` | `ContentListView`, `AppRemoteMedia`, `AppLinkPreviewImage`, `ContentMediaView`, `TrustSection` | Création, visionneuse, liens, vidéos, `TrustedMediaLoader` |
| `LocalSignatureNotifier` | `LocalSignatureState` | App entière | `GetLocalSignature` | `SettingsProfileTile`, `SignatureSection` | Splash, réactions, formulaire de signature |
| `LocaleNotifier` | `Locale` | App entière | — (`SharedPreferences`) | `AppRoot`, `LanguageSection`, `SettingsLanguageTile` | — |
| `ContentAuthorNotifier(id)` | `Signature` | `autoDispose`, par signature | `GetSignature` | `ContentDetailAuthor`, `SignatureHeader`, `SearchResultsHeader` | — |
| `SearchResultsNotifier(criteria)` | `SearchResultsState` | `autoDispose`, par critère | `GetContentsByFlair`, `GetContentsBySignatures`, `GetFilteredContents` | `SearchResultsList`, `SignatureContents` | — |
| `DrawingDraftNotifier` | `Drawing?` | App entière | `GetDrawingDraft`, `SaveDrawingDraft` | — | `DrawingContentForm`, `DrawingEditorNotifier`, `DrawingMenuButton` |
| `RevealedUrlsNotifier` | `Set<String>` | App entière, non persisté | — | `AppUnknownRemoteMedia` | `AppMediaVeil`, `AppRemoteVideoNotifier`, téléchargement de la visionneuse |
| `ReactionCountChangesNotifier` | `List<ReactionCountChange>` | App entière | — | **aucun widget** | `HomeFeedNotifier`, `SearchResultsNotifier` (listen) ; `ReactionComposerSheetNotifier` (publie) |

Ceux qui sont observés par un seul widget mais lus ou écoutés par d'autres (`DrawingDraftNotifier`,
`RevealedUrlsNotifier`) sont globaux parce que plusieurs **écrans** s'en servent : les ranger dans le dossier d'un
widget ferait dépendre un écran d'un autre.

## `PassiveExchangeNotifier`

Démarre et arrête la recherche de pairs, déroule une `ExchangeSession` par connexion, puis fait le ménage. Il est décrit
côté interface dans [06-echange.md](06-echange.md) et côté échange dans [../exchange/README.md](../exchange/README.md).

Il est le seul notifier lu avant `runApp` : Android peut relancer l'app en arrière-plan sans afficher d'écran, et
l'échange doit alors reprendre sans qu'aucun widget le lise.

## `TrustSettingsNotifier`

Porte les listes de domaines de l'utilisateur : qui décide de ce que le téléphone peut contacter. Il est global parce
que tout ce qui affiche un média ou un lien l'observe, et que la section des réglages le modifie : une modification
s'applique **aussitôt** à tout le fil.

Des réglages illisibles ne doivent pas tout ouvrir : `build` retombe sur `defaultTrustSettings`. Ses méthodes de
modification retournent `null` ou le message d'erreur (voir [09-parametres.md](09-parametres.md#domaines-autorisés)).

Après chaque enregistrement, il supprime les contenus devenus inconnus et invalide le fil d'accueil s'il y en a eu.
L'échec de cette suppression n'est pas celui de l'enregistrement : elle sera retentée au prochain démarrage par le
splash.

## `LocalSignatureNotifier`

Charge la signature de l'utilisateur du téléphone. Il est séparé de l'enregistrement (`AppSignatureFormNotifier`) : un
enregistrement en cours ne doit pas faire repasser la page en chargement, ce qui détruirait le formulaire.
`setSignature` remplace la signature chargée après un enregistrement, sans relire le stockage. Voir
[08-signature.md](08-signature.md).

## `LocaleNotifier`

Langue active. `build` est synchrone et part de la langue du téléphone si elle est dans `supportedCodes`, sinon du
français ; `_loadFromPrefs` applique ensuite, de façon asynchrone, la préférence enregistrée si elle est toujours
proposée. Une langue retirée depuis est ignorée. Voir [13-design-system.md](13-design-system.md#localisation).

## `ContentAuthorNotifier`

Une instance par identifiant de signature (`family`), `autoDispose`. Un auteur illisible n'empêche pas de lire le
contenu : en cas d'échec, il retourne `anonymousSignature` plutôt qu'une erreur.

## `SearchResultsNotifier`

Une instance par `SearchCriteria` (`family`), `autoDispose`. Paginé par curseur, avec la même forme d'état que le fil
d'accueil. Voir [07-recherche.md](07-recherche.md).

## `DrawingDraftNotifier`

Brouillon du dessin en cours. Partagé par la page de création, qui le reprend à l'ouverture de l'éditeur, et par
l'éditeur, qui l'enregistre à chaque modification. Voir [05-dessin.md](05-dessin.md#drawingdraftnotifier-global).

## `RevealedUrlsNotifier`

Retient les médias que l'utilisateur a choisi d'afficher malgré un domaine inconnu. Un média voilé ne se dévoile
qu'après confirmation : retenir ce choix le temps de la session évite de redemander à chaque passage dans le fil ou
sur la page de détail. Il n'est **pas persisté** : à la prochaine ouverture de l'app, la prudence reprend le dessus.

Seul `AppUnknownRemoteMedia` l'observe : un dévoilement ne reconstruit que les médias de domaines inconnus, pas tous les
médias.

## `ReactionCountChangesNotifier` : le journal append-only

### Le besoin

Les listes de contenus (fil d'accueil, résultats de recherche) lisent le nombre de réactions de chaque contenu **avec**
le contenu, en une seule requête (`ContentDetailed`). Quand l'utilisateur réagit depuis la page de détail, la liste
restée dessous doit afficher le nouveau nombre, sans tout relire.

On ne peut pas faire observer ce changement par les tuiles : chaque tuile observerait alors un notifier, ce qui annule
l'intérêt de la lecture groupée. On ne peut pas non plus invalider la liste : elle repartirait de la première page et
perdrait sa position.

### La solution

Le notifier qui enregistre la réaction **publie** le changement ; les notifiers de liste l'**écoutent** et corrigent le
seul contenu concerné dans leur propre état.

```mermaid
sequenceDiagram
    participant Sheet as ReactionComposerSheetNotifier
    participant Changes as ReactionCountChangesNotifier
    participant Feed as HomeFeedNotifier
    participant Results as SearchResultsNotifier

    Sheet->>Sheet: SaveReactionUsecase puis CountContentReactionsUsecase
    Sheet->>Changes: publish(contentId, reactionCount)
    Changes-->>Feed: listen : journal complet
    Changes-->>Results: listen : journal complet
    Feed->>Feed: applique les entrées après _appliedReactionChangeCount
    Results->>Results: idem
```

### Pourquoi un journal, et pas le dernier changement

Un notifier en pause (son écran est caché sous un autre) ne reçoit à son retour **que la dernière notification**.
L'utilisateur peut réagir à trois contenus avant de revenir au fil : avec un état « dernier changement seul », deux
changements seraient perdus.

L'état est donc une liste qui ne fait que s'allonger. Chaque auditeur retient combien d'entrées il a déjà appliquées :

```dart
// lib/application/screens/home/home_feed/home_feed.notifier.dart
void _applyReactionCountChanges(List<ReactionCountChange> changes) {
  final pending = changes.skip(_appliedReactionChangeCount);
  _appliedReactionChangeCount = changes.length;
  final current = state.value;
  // Pendant un chargement, la liste lue ensuite inclura déjà ces réactions.
  if (current == null || state.isLoading) {
    return;
  }
  state = AsyncData(/* … */ ReactionCountChangesNotifier.apply(current.contents, pending) /* … */);
}
```

Trois détails :

- Dans `build`, l'auditeur initialise son compteur à la longueur actuelle du journal **avant** de lire sa première
  page : cette page inclut déjà les réactions enregistrées jusqu'ici.
- `ReactionCountChangesNotifier.apply` est une méthode statique partagée par les auditeurs : quand un contenu apparaît
  plusieurs fois dans les changements, le plus récent l'emporte.
- Le journal reste minuscule : une entrée par réaction enregistrée pendant la session de l'app.

### Ajouter un nouveau `*ChangesNotifier`

1. Le nommer d'après le changement qu'il porte : `<Chose>ChangesNotifier`, dans `application/notifiers/`.
2. Un état `List<<Chose>Change>` vide au départ, et une méthode `publish(...)` qui ajoute une entrée.
3. Dans chaque notifier auditeur : un compteur `_applied<Chose>ChangeCount`, initialisé dans `build` avant la lecture,
   et un `ref.listen` qui applique `changes.skip(compteur)`.
4. Aucun widget ne l'observe.
