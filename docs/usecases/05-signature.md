# Scope `signature` : le profil local et les auteurs

Une signature, c'est un pseudo, un bedbug animé, une couleur, une courte description et des réseaux. **Ce n'est pas une
identité** : sans serveur, rien ne la vérifie, et n'importe qui peut signer sous n'importe quel pseudo. Elle donne du
style aux auteurs, elle ne les authentifie pas. L'entité et ses règles statiques (`isValidPseudo`,
`isValidAvatarFrames`, `isValidBio`) sont décrites dans [`../entites/`](../entites/).

Trois identifiants comptent dans ce scope :

| Identifiant | Sens |
| ------------- | --------------------------------------------------------------------------------- |
| `local` | La signature de l'utilisateur du téléphone, portée par les contenus qu'il crée signés |
| `anonymous` | La signature anonyme, codée en dur et jamais stockée en base |
| `peer-…` | Une signature reçue d'un pair, identifiée par l'empreinte de ses champs (voir [10-exchange.md](10-exchange.md)) |

Dossier : [`lib/logic/usecases/signature/`](../../lib/logic/usecases/signature/).

| Use case | En une ligne | Appelé par |
| --------------------------------- | -------------------------------------------- | ------------------------------- |
| `GetLocalSignatureUsecase` | Lire le profil de l'utilisateur | `LocalSignatureNotifier` |
| `SaveLocalSignatureUsecase` | Valider, normaliser et enregistrer ce profil | `AppSignatureFormNotifier` |
| `GetSignatureUsecase` | Retrouver le visage de l'auteur d'un contenu | `ContentAuthorNotifier` |
| `GetSignatureSuggestionsUsecase` | Autocomplétion des pseudos | `SearchSuggestionsNotifier` |

### `GetLocalSignatureUsecase`

[`get_local_signature.usecase.dart`](../../lib/logic/usecases/signature/get_local_signature/get_local_signature.usecase.dart)

**Besoin.** Le profil est ce qui donne du style aux contenus créés sur ce téléphone. Il est lu pour être édité, et pour
savoir au démarrage si l'utilisateur l'a déjà configuré.

| | |
| ------------ | ------------------------------------------------------------------- |
| Params | `NoParams` |
| Résultat | `Signature?` : `null` tant que l'utilisateur ne l'a jamais enregistré |
| Dépendances | `SignatureRepository.getLocal` |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `LocalSignatureNotifier`, lu notamment par `SplashNotifier` au démarrage |

### `SaveLocalSignatureUsecase`

[`save_local_signature.usecase.dart`](../../lib/logic/usecases/signature/save_local_signature/save_local_signature.usecase.dart)

**Besoin.** Ce profil sera diffusé avec chaque contenu signé de l'utilisateur. Il est donc normalisé **une fois pour
toutes**, ici, plutôt que de faire confiance à la saisie brute.

Ce qu'il fait, dans l'ordre :

1. `trim` du pseudo, de chaque frame du bedbug et de la description.
2. Refus si `Signature.isValidPseudo`, `isValidAvatarFrames` ou `isValidBio` refuse.
3. Pour chaque réseau, `SocialNetwork.normalizeHandle` nettoie la saisie (URL collée, `@` en tête, espaces) ; un
   réseau laissé vide ou invalide est simplement retiré.
4. Vitesse du ghost et vitesse d'animation ramenées dans leurs bornes (`clamp`), pas refusées.
5. Description vide → `null`.
6. La date de création d'origine est **conservée** d'un enregistrement à l'autre : seule `updatedAt` change.

| | |
| ------------ | ------------------------------------------------------------------------------------------------ |
| Params | `pseudo`, `avatarFrames`, `colorArgb`, `ghostSpeed`, `avatarFrameSpeed`, `socialLinks`, `bio`, `bioFont` (saisie brute) |
| Résultat | La `Signature` enregistrée, d'identifiant `local` |
| Dépendances | `SignatureRepository` (`getLocal`, `saveLocal`) |

| Échec | Quand |
| ---------------- | --------------------------------------------------------- |
| `invalidProfile` | Pseudo, bedbug ou description invalide après `trim` |
| `storageError` | `DataException` ou `DatasourceException` |
| `unknown` | Erreur imprévue |

**Appelant.** `AppSignatureFormNotifier`, qui porte le formulaire de signature réutilisé par l'écran de premier
lancement et par les paramètres.

### `GetSignatureUsecase`

[`get_signature.usecase.dart`](../../lib/logic/usecases/signature/get_signature/get_signature.usecase.dart)

**Besoin.** Un contenu ne porte que l'identifiant de sa signature. Pour lui donner un visage sur la page de détail,
on cherche ce profil sur le téléphone. Règle : **on n'affiche jamais un auteur qu'on ne connaît pas**. Un contenu
anonyme, ou dont la signature est inconnue (profil jamais configuré, signature reçue invalide), est présenté avec
`anonymousSignature`.

| | |
| ------------ | ---------------------------------------------------------------------------- |
| Params | `signatureId` |
| Résultat | `Signature` : jamais `null`, `anonymousSignature` en repli |
| Dépendances | `SignatureRepository.getById` (pas appelé pour `anonymous`) |
| Échecs | `invalidData`, `storageError`, `unknown` |
| Appelant | `ContentAuthorNotifier` |

### `GetSignatureSuggestionsUsecase`

[`get_signature_suggestions.usecase.dart`](../../lib/logic/usecases/signature/get_signature_suggestions/get_signature_suggestions.usecase.dart)

**Besoin.** Comme pour les flairs, l'utilisateur ne peut pas deviner quelles signatures existent sur son téléphone :
on les lui propose pendant la frappe. Plusieurs signatures peuvent porter le même pseudo : chacune est proposée à
part, reconnaissable à son bedbug.

| | |
| ------------ | ------------------------------------------------------------------------------- |
| Params | `input` (saisie brute, préfixe `s/` facultatif et insensible à la casse) |
| Résultat | `List<Signature>`, au plus `maxSignatureSuggestions` (4) ; vide si la saisie est vide |
| Dépendances | `SignatureRepository.getAllWithPseudoStartingWith` |
| Échecs | `invalidData`, `storageError`, `unknown` |

La signature anonyme n'est jamais proposée : elle ne désigne personne, filtrer dessus n'a pas de sens. Comme elle
n'est jamais stockée en base, ce filtre est un garde-fou plutôt qu'un cas courant.

**Appelant.** `SearchSuggestionsNotifier`, en parallèle de `GetFlairSuggestionsUsecase` (voir
[02-feed.md](02-feed.md)). Choisir une suggestion ouvre la recherche par signature (`GetContentsBySignaturesUsecase`).
