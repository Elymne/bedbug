# Scope `exchange` : les décisions d'un échange

Ce document ne parle **que** des décisions métier prises en Dart pendant et autour d'un échange : quoi proposer, quoi
choisir, quoi accepter, quoi noter. Le reste (radio BLE, service Android, protocole de trames, `ExchangeSession`) est
raconté dans [`../exchange/`](../exchange/), en particulier [`../exchange/05-contenus.md`](../exchange/05-contenus.md)
pour la vue d'ensemble de ce que les use cases ci-dessous décident.

Dossier : [`lib/logic/usecases/exchange/`](../../lib/logic/usecases/exchange/).

| Use case | En une ligne | Appelé par |
| ----------------------------------- | -------------------------------------------------------- | -------------------------------- |
| `StartPeerLinkUsecase` | Démarrer la recherche de téléphones proches | `PassiveExchangeNotifier` |
| `StopPeerLinkUsecase` | L'arrêter | `PassiveExchangeNotifier` |
| `BuildExchangeOfferUsecase` | Construire l'OFFER : ce que je propose | `ExchangeSession` |
| `SelectFromExchangeOfferUsecase` | Construire la REQUEST : ce que je veux dans ton offre | `ExchangeSession` |
| `BuildExchangeBundleUsecase` | Construire le DATA : ce que tu m'as demandé | `ExchangeSession` |
| `ImportExchangeBundleUsecase` | Vérifier et enregistrer le DATA reçu | `ExchangeSession` |
| `RecalculateBroadcastScoresUsecase` | Faire vieillir la priorité de diffusion | `PassiveExchangeNotifier` |
| `SaveExchangeLogUsecase` | Noter une rencontre dans le journal | `PassiveExchangeNotifier` |
| `GetExchangeLogsUsecase` | Lire le journal | `ExchangeLogsListNotifier` |

Les messages (`ExchangeOffer`, `ExchangeRequest`, `ExchangeBundle`) et leur encodage (JSON compressé zlib) sont dans
[`exchange_codec.gateway.dart`](../../lib/infra/gateways/exchange/exchange_codec/exchange_codec.gateway.dart). Les
use cases de la session prennent et rendent des **octets déjà encodés** : la session ne fait que les transporter.

## Un échange, côté logique métier

Chaque téléphone joue les deux rôles en même temps. Le schéma montre un seul sens : Alice propose, Bob choisit.

```mermaid
sequenceDiagram
  participant SA as Session d'Alice
  participant O as BuildExchangeOfferUsecase
  participant SB as Session de Bob
  participant Sel as SelectFromExchangeOfferUsecase
  participant B as BuildExchangeBundleUsecase
  participant I as ImportExchangeBundleUsecase
  participant P as PassiveExchangeNotifier (Bob)

  SA->>O: après le HELLO
  O-->>SA: offre encodée (50 contenus au plus)
  SA->>SB: OFFER
  SB->>Sel: offerBytes
  Sel-->>SB: demande encodée (30 contenus / 200 Ko au plus)
  SB->>SA: REQUEST
  SA->>B: requestBytes
  B-->>SA: lot encodé
  SA->>SB: DATA
  SB->>I: demande envoyée + lot reçu
  I-->>SB: ExchangeImportReport
  SB->>SA: DONE
  Note over P: fin de session
  P->>P: DeleteUntrustedContents
  P->>P: RecalculateBroadcast / Display / Survival Scores
  P->>P: EnforceStorageLimit
  P->>P: SaveExchangeLog
```

Quand un use case de la session échoue, `ExchangeSession` arrête l'échange. Elle distingue la faute du pair
(`invalidOffer`, `invalidRequest`, `invalidBundle` → `protocolViolation`) d'une panne locale (tout le reste →
`localError`). Ces échecs viennent d'une `DataException` levée par le codec, au premier champ mal typé.

## Proposer, choisir, envoyer

### `BuildExchangeOfferUsecase`

[`build_exchange_offer.usecase.dart`](../../lib/logic/usecases/exchange/build_exchange_offer/build_exchange_offer.usecase.dart)

**Besoin.** Un échange commence par proposer, pas par envoyer : on ne sait pas encore ce que le pair possède, et
pousser à l'aveugle gaspillerait une bande passante BLE rare (de l'ordre de 30 Ko/s).

**Ce que contient l'offre.**

- Les `priorityOfferedContents` (35) contenus de plus fort `broadcastScore`, du plus au moins prioritaire. Les contenus
  de l'utilisateur ont toujours `1.0` : ils sont toujours proposés en premier.
- Complétés **au hasard** jusqu'à `maxOfferedContents` (50). Sans ce tirage, une offre faite des seuls plus
  prioritaires proposerait toujours les mêmes, et les autres ne circuleraient plus.
- Pour chaque contenu : son identifiant, son poids, son nombre de réactions et la date de la plus récente. Un pair
  qui possède déjà le contenu peut ainsi ne demander que les réactions qui lui manquent.

| | |
| ------------ | --------------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `Uint8List` : l'offre encodée |
| Dépendances | `ContentRepository` (`getTopSummariesByBroadcastScore`, `getRandomSummariesExcluding`), `ExchangeCodecGateway`, `Random` |
| Échecs | `storageError`, `unknown` |

### `SelectFromExchangeOfferUsecase`

[`select_from_exchange_offer.usecase.dart`](../../lib/logic/usecases/exchange/select_from_exchange_offer/select_from_exchange_offer.usecase.dart)

**Besoin.** **C'est celui qui reçoit qui choisit, et au hasard.** Un pair ne peut pas imposer ce qui circule, et deux
téléphones qui reçoivent la même offre ne repartent pas avec les mêmes contenus : la diffusion se diversifie.

**Les étapes.**

1. **Assainir l'offre** : tronquée à 50 contenus, doublons et poids négatifs ignorés. Une offre plus longue que ce
   qu'envoie un pair honnête ne doit rien coûter.
2. **Écarter** ce que le téléphone possède déjà, et ce qu'il a déjà vu (`SeenContentRepository`) : reçu ou supprimé
   dans les 30 derniers jours.
3. **Pondérer** chaque candidat par sa place dans l'offre : de `1` pour le premier à `selectionWeightFloor` (`0.2`)
   pour le dernier, linéairement. Le dernier garde une chance sur cinq face au premier.
4. **Tirer sans remise** (algorithme d'Efraimidis et Spirakis) : chaque candidat reçoit la clé `u^(1/poids)`, et l'ordre
   des clés décroissantes est un tirage proportionnel aux poids.
5. **Remplir le budget** dans cet ordre : au plus `maxContents` (30) contenus et `maxBytes` (200 Ko avant compression).
   Un contenu trop lourd pour ce qui reste est **sauté**, pas bloquant : les petits suivants passent.
6. **Réactions seules** : parmi les contenus déjà possédés, ceux dont le pair annonce une réaction plus récente ou plus
   de réactions sont ajoutés à `reactionContentIds`, au plus `maxReactionRefreshContents` (20).

| | |
| ------------ | ---------------------------------------------------------------------------------- |
| Params | `offerBytes`, `maxContents` (défaut 30), `maxBytes` (défaut `defaultMaxRequestedBytes`, 200 Ko) |
| Résultat | `Uint8List` : la demande encodée, que la session garde pour l'import |
| Dépendances | `ContentRepository.getSummariesByIds`, `SeenContentRepository.getSeenAmong`, `ExchangeCodecGateway`, `Random` |

| Échec | Quand |
| -------------- | ----------------------------------------------- |
| `invalidOffer` | Offre illisible ou d'une version inconnue |
| `storageError` | `DatasourceException` |
| `unknown` | Erreur imprévue |

Le budget de 200 Ko vient d'une mesure en BLE (environ 30 Ko/s, texte compressé environ trois fois) : il passe en deux
à trois secondes, ce que dure une rencontre brève. Voir
[`select_from_exchange_offer.config.dart`](../../lib/logic/usecases/exchange/select_from_exchange_offer/select_from_exchange_offer.config.dart).

### `BuildExchangeBundleUsecase`

[`build_exchange_bundle.usecase.dart`](../../lib/logic/usecases/exchange/build_exchange_bundle/build_exchange_bundle.usecase.dart)

**Besoin.** Répondre à la demande du pair : les contenus demandés, **toutes** leurs réactions, et les réactions des
contenus dont seules les réactions étaient demandées.

**Règles notables.**

- **Aucun identifiant de signature ne sort du téléphone.** Sans serveur, un identifiant ne prouve rien, et le
  `signatureId` `local` des contenus de l'utilisateur prendrait chez le pair la signature de ce pair. Chaque contenu
  emporte donc la **signature complète** de son auteur, lue avec lui (`ContentDetailed`). Un contenu anonyme, ou dont
  la signature n'est plus connue, part sans signature.
- **Les réactions partent sans auteur** : elles ne l'affichent pas.
- La demande est tronquée aux limites du protocole (30 contenus, 20 rafraîchissements de réactions) : un pair ne peut
  pas faire lire toute la base.

| | |
| ------------ | -------------------------------------------------------------------------------------- |
| Params | `requestBytes` |
| Résultat | `Uint8List` : le lot encodé |
| Dépendances | `ContentRepository.getDetailedByIds`, `ReactionRepository.getAllByContentIds`, `ExchangeCodecGateway` |

| Échec | Quand |
| ---------------- | ----------------------------------------- |
| `invalidRequest` | Demande illisible ou d'une version inconnue |
| `storageError` | `DatasourceException` |
| `unknown` | Erreur imprévue |

## Accepter : `ImportExchangeBundleUsecase`

[`import_exchange_bundle.usecase.dart`](../../lib/logic/usecases/exchange/import_exchange_bundle/import_exchange_bundle.usecase.dart)

**Besoin.** Tout ce qui arrive d'un pair est falsifiable. Ce use case est **la frontière** : rien n'est cru sans être
vérifié ou recalculé. C'est le use case le plus dense du projet.

```mermaid
flowchart TD
  start([requestBytes + bundleBytes]) --> decode[décoder demande et lot]
  decode --> purge[oublier les « déjà vus » de plus de 30 jours]
  purge --> loop{pour chaque contenu reçu}
  loop --> asked{demandé, ni possédé, ni déjà vu, pas en double ?}
  asked -- non --> rej[rejeté]
  asked -- oui --> sig[valider la signature jointe, ou anonyme]
  sig --> fields[fixer les champs propres à l'appareil]
  fields -- flair ou médias invalides --> rej
  fields --> limits{dessin valide et poids recalculé ≤ 128 Ko ?}
  limits -- non --> rej
  limits -- oui --> save[ContentRepository.addOne]
  save --> loop
  loop -- fini --> sigs[enregistrer les signatures retenues]
  sigs --> seen[mémoriser TOUS les contenus reçus comme déjà vus]
  seen --> reactions[importer les réactions via MergeReactionsService]
  reactions --> report([ExchangeImportReport])
```

**Les contenus.**

- **Liste blanche** : seul ce qui figure dans la demande envoyée est accepté. Un pair ne peut pas pousser de contenu
  non sollicité.
- Un contenu **déjà possédé ou déjà vu n'est jamais remplacé**.
- **Champs propres à l'appareil**, jamais crus. La provenance (`public`) et les scores de départ (`1`) sont posés dès
  le décodage, par le codec. Le use case fixe le reste : `bounce` borné à `maxReceivedBounce` (1000) puis `+ 1`,
  dates futures ramenées à maintenant (et `updatedAt` jamais avant `createdAt`), flair normalisé (`toFlair()`, refusé
  s'il dépasse sa longueur maximale). Un contenu média doit avoir entre 1 et `maxMediaPerContent` médias.
- **Mêmes limites qu'un contenu local** : `Drawing.isValid`, poids recalculé par `Content.sizeInBytesOf` (celui annoncé
  n'est pas fiable), et un plafond `maxReceivedContentBytes` (128 Ko) : au-delà, un contenu reçu ne sert qu'à remplir le
  stockage.
- Un contenu qui échoue à l'écriture est rejeté **sans** faire échouer l'import des suivants (l'erreur est
  journalisée).
- **Tous** les contenus reçus, même rejetés, sont mémorisés comme déjà vus : ils ne seront pas redemandés.

**Les signatures.**

- Mêmes règles que pour le profil local : `isValidPseudo`, `isValidAvatarFrames`, `isValidBio`, et chaque identifiant
  de réseau doit respecter le `handlePattern` de son réseau. Les vitesses sont bornées plutôt que refusées ; une
  couleur hors de 32 bits devient la couleur par défaut. Une signature invalide est ignorée : le contenu s'affiche en
  anonyme.
- **Identifiant local = empreinte** (FNV-1a 64 bits) de tous les champs visibles, préfixée par `peer-`. Deux contenus
  portant exactement la même signature se retrouvent sous la même page `s/pseudo` ; la moindre différence donne une
  autre signature. L'empreinte n'a aucun rôle de sécurité : copier une signature suffit déjà à s'en servir. Le
  préfixe garantit qu'aucune signature reçue ne prend l'identifiant `local`.

**Les réactions.**

- Acceptées seulement sur un contenu présent sur le téléphone **et** dont les réactions ont été demandées (contenus
  demandés + `reactionContentIds`).
- Doublons d'identifiant rejetés ; au-delà de `maxReactionsPerContent` réactions reçues pour un même contenu, le reste
  est rejeté.
- **Une réaction reçue ne remplace jamais celle de l'utilisateur** : si son identifiant est celui d'une réaction locale
  (relayée par un pair puis revenue), elle est rejetée. Sinon elle remplacerait l'originale sous un autre auteur.
- **L'identifiant tient lieu d'auteur** (`authorId = id`) : les réactions voyagent sans auteur, et l'auteur réutilise
  le même identifiant quand il modifie sa réaction (voir [03-reaction.md](03-reaction.md)).
- Dates bornées comme pour les contenus, puis tout le lot passe par
  [`MergeReactionsService`](services.md#mergereactionsservice) : validité, une par auteur, plafond. Une version plus
  ancienne que celle connue compte comme importée (elle n'est simplement pas écrite). Un échec d'écriture du service
  rejette tout le lot, qui reste cohérent.

| | |
| ------------ | ------------------------------------------------------------------------------------------ |
| Params | `requestBytes` (la demande **envoyée**, qui sert de liste blanche), `bundleBytes` (le lot reçu) |
| Résultat | `ExchangeImportReport` : `importedContents`, `rejectedContents`, `importedReactions`, `rejectedReactions` |
| Dépendances | `ContentRepository`, `ReactionRepository`, `SeenContentRepository`, `SignatureRepository`, `ExchangeCodecGateway`, `MergeReactionsService` |
| Config | `maxReceivedContentBytes = 128 Ko`, `maxReceivedBounce = 1000`, `seenContentRetention = 30 jours`, `peerSignatureIdPrefix = 'peer-'` |

| Échec | Quand |
| --------------- | ----------------------------------------------------------- |
| `invalidBundle` | Lot ou demande illisible, d'une version inconnue, trop volumineux |
| `storageError` | `DatasourceException` hors de l'écriture d'un contenu |
| `unknown` | Erreur imprévue |

`ExchangeImportReport` est un value object propre à ce use case, dans `import_exchange_bundle.result.dart`. Le
`PassiveExchangeNotifier` le recopie dans le journal.

## Autour de l'échange

### `StartPeerLinkUsecase`

[`start_peer_link.usecase.dart`](../../lib/logic/usecases/exchange/start_peer_link/start_peer_link.usecase.dart)

**Besoin.** Les contenus ne circulent que si des téléphones se rencontrent : c'est le point d'entrée du transfert
passif. Il distingue les causes d'échec parce que chacune appelle un geste différent de l'utilisateur.

| | |
| ------------ | ---------------------------------------------------------------------------- |
| Params | `isPermissionRequested` : `true` pour demander les permissions, ce qui exige un écran ouvert |
| Résultat | `void` |
| Dépendances | `PeerLinkGateway` (`requestPermissions`, `start`) |

| Échec | Quand |
| ------------------ | ------------------------------------------------------------------ |
| `permissionDenied` | Permissions refusées (à la demande, ou constaté par Android) |
| `bluetoothOff` | Bluetooth désactivé |
| `unavailable` | Le téléphone ne le permet pas, Android refuse, ou erreur imprévue |

**Appelant.** `PassiveExchangeNotifier` : au démarrage, **sans** demander les permissions (aucun écran n'est forcément
là pour les afficher) si l'échange était activé ; sur la case à cocher, **avec** demande. Le choix est ensuite
enregistré dans les réglages (voir [06-settings.md](06-settings.md)).

### `StopPeerLinkUsecase`

[`stop_peer_link.usecase.dart`](../../lib/logic/usecases/exchange/stop_peer_link/stop_peer_link.usecase.dart)

**Besoin.** L'échange tourne en arrière-plan et consomme de la batterie : l'utilisateur doit pouvoir le couper à tout
moment.

| | |
| ------------ | ------------------------------------- |
| Params | `NoParams` |
| Résultat | `void` |
| Dépendances | `PeerLinkGateway.stop` |
| Échecs | `unavailable` (le service n'a pas répondu, ou erreur imprévue) |
| Appelant | `PassiveExchangeNotifier.setEnabled(false)`, après avoir annulé la session en cours |

### `RecalculateBroadcastScoresUsecase`

[`recalculate_broadcast_scores.usecase.dart`](../../lib/logic/usecases/exchange/recalculate_broadcast_scores/recalculate_broadcast_scores.usecase.dart)

**Besoin.** Décider quoi proposer en priorité aux pairs. La fenêtre de propagation se referme vite : un contenu
fraîchement reçu doit être poussé pendant qu'il est « chaud », puis laisser la place une fois qu'il a largement
circulé. Sans recalcul, la prochaine offre proposerait toujours les mêmes contenus.

```text
ageScore       = 0.5 ^ (âge en jours / broadcastHalfLifeDays de sa provenance)
bouncePenalty  = 0.2 × min(bounce, 10) / 10
broadcastScore = clamp(ageScore − bouncePenalty, 0, 1)
```

| Provenance | Demi-vie de diffusion |
| ------------ | --------------------- |
| `public` | 2 jours |
| `subscribed` | 5 jours |
| `favorited` | 14 jours |
| `owned` | jamais recalculé, reste à `1.0` : toujours diffusé en priorité |

Ici les rebonds sont une **pénalité** (plus un contenu a circulé, moins il est utile de le pousser), alors qu'ils
sont un bonus pour l'affichage et la survie. Elle reste modeste : `bounce` n'est pas vérifiable, il ne doit jamais
suffire à faire tomber à zéro un contenu encore frais.

| | |
| ------------ | --------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `void` |
| Dépendances | `ContentRepository.getReceivedScoreSummaries`, `updateBroadcastScores` |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `PassiveExchangeNotifier`, après chaque échange |

### `SaveExchangeLogUsecase`

[`save_exchange_log.usecase.dart`](../../lib/logic/usecases/exchange/save_exchange_log/save_exchange_log.usecase.dart)

**Besoin.** Les échanges se passent en poche, sans témoin. Sans trace, rien ne permettrait de savoir pourquoi un
contenu n'est pas arrivé.

**Règles notables.**

- C'est la **frontière entre le protocole et le journal** : la session parle en trames (`ExchangeFrameType`), le
  journal en étapes (`ExchangeLogStep`). Le use case traduit l'une en l'autre, pour que le journal ne dépende pas du
  protocole. Une trame `error` n'a pas d'étape.
- Le journal garde au plus `maxExchangeLogs` (300) traces : les plus anciennes sont supprimées après chaque ajout.

| | |
| ------------ | ------------------------------------------------------------------------------------------ |
| Params | `startedAt`, `peerAddress`, `outcome`, `isInitiator`, `duration`, `awaitedFrame`, octets envoyés et reçus, compteurs de l'import, `removedContents` |
| Résultat | `void` |
| Dépendances | `ExchangeLogRepository` (`addOne`, `keepNewest`) |
| Échecs | `storageError`, `unknown` |

**Appelant.** `PassiveExchangeNotifier` : après chaque session (avec le rapport d'import et le nombre de contenus
supprimés par `EnforceStorageLimitUsecase`), et pour chaque tentative sans échange (connexion ratée, pair ignoré
car vu trop récemment).

### `GetExchangeLogsUsecase`

[`get_exchange_logs.usecase.dart`](../../lib/logic/usecases/exchange/get_exchange_logs/get_exchange_logs.usecase.dart)

**Besoin.** Diagnostiquer un transfert sans brancher le téléphone à un ordinateur.

| | |
| ------------ | ----------------------------------------------- |
| Params | `NoParams` |
| Résultat | `List<ExchangeLog>`, du plus récent au plus ancien |
| Dépendances | `ExchangeLogRepository.getAllNewestFirst` |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `ExchangeLogsListNotifier` (écran du journal) |
