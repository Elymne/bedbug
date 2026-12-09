# La signature : création, page publique, formulaire

Code : `lib/application/screens/signature_setup/`, `lib/application/screens/signature/`,
`lib/application/widgets/signature/`, `lib/application/notifiers/local_signature.notifier.dart`.

Routes : `/signature-setup`, `/signatures/:id`, `/settings/signature`, `/avatar-picker`.

## Une signature n'est pas un compte

Sans serveur, rien n'empêche quelqu'un d'autre de signer sous le même pseudo. Une signature est un **style** : un
pseudo, un bedbug (kaomoji, éventuellement animé), une couleur et une intensité d'effet ghost, une description et des
liens vers des réseaux. Les contenus et les réactions la portent. Voir [../entites/](../entites/).

Toute l'interface doit le faire comprendre, parce que le formulaire ressemble à une inscription.

## La création de la signature

`SignatureSetupScreen` est la première page vue après l'installation. Le splash y envoie tant que l'appareil n'a pas de
signature (voir [01-navigation.md](01-navigation.md#le-splash)).

- À l'arrivée, `SignatureInfoDialog` explique qu'une signature est un style, **pas un compte**, et qu'elle voyage avec
  les contenus. La popup s'ouvre après la première frame (`addPostFrameCallback`) : la page doit exister pour lui
  servir de fond.
- La page n'a ni bouton retour ni accès direct à l'accueil. L'enregistrement est la seule sortie, par
  `context.go(homePath)`.
- Le formulaire est `AppSignatureForm`, partagé avec les paramètres.

Pourquoi l'imposer avant l'accueil ? Les contenus publiés et les réactions portent la signature locale : autant la
choisir avant de commencer.

## Le formulaire de profil : `AppSignatureForm`

Widget partagé (`widgets/signature/`), utilisé par la création de signature et par `/settings/signature`. Seuls le
libellé du bouton (`submitLabel`) et la suite d'un enregistrement réussi (`onSaved`) diffèrent :

| Utilisé par | `onSaved` |
| ----------- | --------- |
| `SignatureSetupScreen` | `context.go(homePath)` |
| `SignatureSection` | Snackbar « profil enregistré » |

### Ce que voit l'utilisateur

En tête, un aperçu en direct : le bedbug avec son effet ghost dans la couleur choisie, le pseudo et la description.
L'aperçu reste collé en haut pendant le défilement (`AppStickyTop`), pour montrer l'effet de chaque réglage. Viennent
ensuite les champs :

| Contrôle | Type | Validators / formateurs |
| -------- | ---- | ----------------------- |
| `_pseudoControl` | `String` | `NotEmptyValidator`, `PseudoValidator` |
| `_bioControl` | `String` | `SignatureBioValidator` (optionnelle) |
| `_bioFontControl` | `TextFont` | — (`AppTextFontSelector`) |
| `_avatarTextControl` | `String` | `NotEmptyValidator`, `AvatarTextValidator`, formateur `AvatarTextInputFormatter` |
| `_catalogFramesControl` | `List<String>?` | — (frames d'un bedbug animé choisi dans le catalogue) |
| `_colorControl` | `Color` | — (`AppGhostColorSelector`) |
| `_ghostSpeedControl` | `double` | — (`AppGhostSpeedSlider`) |
| `_avatarFrameSpeedControl` | `double` | — (`AppAvatarFrameSpeedSlider`, seulement pour un bedbug animé) |
| `_socialLinksControl` | `Map<SocialNetwork, String>` | — (`SocialLinksEditor`) |

### Le bedbug : saisi ou choisi

Le champ ne permet de saisir qu'**une** frame. Une animation ne vient que du catalogue (`/avatar-picker`) :

- choisir un bedbug du catalogue met sa première frame dans le champ et retient toutes ses frames dans
  `_catalogFramesControl` ;
- l'animation reste choisie tant que le champ affiche cette première frame ;
- dès que l'utilisateur tape autre chose, son bedbug redevient fixe.

`AvatarTextInputFormatter` ignore toute frappe qui ferait apparaître un mot dans le bedbug
(`Signature.isValidAvatarText`) : l'utilisateur ne peut pas en écrire un, plutôt que de se voir refuser l'enregistrement
après coup.

### Les liens vers les réseaux

`SocialLinksEditor` ajoute un lien en deux étapes : choisir un réseau (parmi ceux pas encore renseignés, avec une
`AppSelectBox` qui ouvre `/select-options`), puis saisir l'identifiant dans `SocialHandleDialog`, où l'URL se construit
sous les yeux de l'utilisateur. Le validator `SocialHandleValidator` reçoit le réseau à sa création.

Ajouter LinkedIn ouvre `LinkedinClickChallengeDialog`, qui exige 100 clics (`linkedinRequiredClicks`). Au bout,
`ClownBedbugDialog` affiche un bedbug clown et « BOUFON ! », sans rien ajouter. C'est volontaire. Le compteur vit dans
`LinkedinClickChallengeDialogNotifier`, `autoDispose`, qui repart de zéro à chaque ouverture.

### L'enregistrement

```mermaid
sequenceDiagram
    participant Form as AppSignatureForm
    participant Save as AppSignatureFormNotifier
    participant Uc as SaveLocalSignatureUsecase
    participant Local as LocalSignatureNotifier

    Form->>Save: save(pseudo, frames, couleur, …)
    Save->>Uc: SaveLocalSignatureParams
    Uc-->>Save: Signature ou échec
    Save-->>Form: état savedSignature / failureMessage
    Form->>Local: setSignature(savedSignature) (dans ref.listen)
    Form->>Form: onSaved()
```

Pourquoi deux notifiers ? `LocalSignatureNotifier` **charge** la signature, `AppSignatureFormNotifier`
**l'enregistre**. Si l'enregistrement passait par le notifier de lecture, `SignatureSection` (qui l'observe) repasserait
en chargement et détruirait le formulaire en cours d'édition. Après un succès, `setSignature` remplace la signature
chargée sans relire le stockage, et sans repasser par un état de chargement.

`AppSignatureForm` observe `AppSignatureFormNotifier` (pour le chargement du bouton) et l'écoute (pour la suite), avec
le `if (next.isLoading) return;` de rigueur.

## `LocalSignatureNotifier` (global)

`AsyncNotifier<LocalSignatureState>` sans `autoDispose`, qui appelle `GetLocalSignatureUsecase`. L'état porte la
signature (`null` si jamais configurée) ou un message d'erreur.

| Qui | Comment |
| --- | ------- |
| `SplashNotifier` | `read(...future)` : décider s'il faut créer la signature |
| `SettingsProfileTile` | `watch` : afficher le pseudo dans le menu |
| `SignatureSection` | `watch` : préremplir le formulaire |
| `ContentReactionsSection` | `read` au tap : bedbug par défaut d'une nouvelle réaction |
| `AppSignatureForm` | `read(...notifier).setSignature` après un enregistrement |

## La page d'une signature

`SignatureScreen` (`/signatures/:id`) montre une signature en grand, puis les contenus qu'elle a signés. Elle s'ouvre
depuis les suggestions de recherche, ou en touchant l'auteur sur la page de détail d'un contenu.

```mermaid
flowchart TD
    screen["SignatureScreen (statique, NestedScrollView)"]
    screen --> header["SignatureHeader"]
    screen --> contents["SignatureContents"]
    contents --> list["ContentListView"]
    header -. watch .-> author["ContentAuthorNotifier(signatureId)"]
    contents -. watch .-> results["SearchResultsNotifier(SignatureSearchCriteria)"]
    author --> getSignature["GetSignatureUsecase"]
    results --> bySig["GetContentsBySignaturesUsecase"]
```

- L'en-tête (retour, bedbug en grand plafonné à 140 px de haut, pseudo, description, réseaux en tags) défile avec la
  liste, dans un `NestedScrollView`, pour que le grand bedbug ne prenne pas toute la place.
- Le temps de charger, l'en-tête présente la signature anonyme : la mise en page reste stable.
- La liste réutilise `SearchResultsNotifier` avec un `SignatureSearchCriteria`. Voir [07-recherche.md](07-recherche.md).

L'identifiant est encodé dans l'URL (`Uri.encodeComponent`) par les appelants, et relu par `state.pathParameters['id']`.

## Les widgets de signature

Tous dans `lib/application/widgets/signature/`, détaillés dans
[12-widgets-partages.md](12-widgets-partages.md#signature) :

| Widget | Rôle |
| ------ | ---- |
| `AppSignatureAvatar` | Bedbug d'une signature, animé frame après frame, avec son effet ghost |
| `AppBedbugFrames` | Bedbug affiché frame après frame, à la largeur de sa frame la plus large |
| `AppSignatureBio` | Description centrée, dans sa police |
| `AppGhostColorSelector` | Pastilles de couleur et color picker libre |
| `AppGhostSpeedSlider`, `AppAvatarFrameSpeedSlider` | Curseurs aux bornes du domaine |
| `SocialLinksEditor`, `SocialHandleDialog` | Liens vers les réseaux |
