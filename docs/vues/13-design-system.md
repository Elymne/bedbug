# Le design system

Code : `lib/application/style/`, `lib/application/widgets/icons/app_icon.widget.dart`, `assets/icons/`,
`lib/application/validators/`, `lib/application/formatters/`, `lib/application/l10n/`, `lib/application/drawing/`.

Ce document décrit les briques communes de l'interface. Les règles qui les imposent (pas de `Color(0xFF…)` dans un
widget, pas d'`Icon`, pas de texte en dur…) sont dans [../../CLAUDE.md](../../CLAUDE.md).

## Couleurs : `AppColors`

`lib/application/style/app_colors.dart`. Un widget n'écrit jamais une couleur littérale : il prend une constante de
`AppColors`, quitte à l'y ajouter d'abord. Un changement de teinte se fait ainsi en un seul endroit.

| Famille | Constantes |
| ------- | ---------- |
| Marque | `primary` (rose `#FF7DA4`), `secondary` (bleu ciel) |
| Fonds | `background` (crème), `backgroundLight` (fond des réactions), `surface` (blanc), `surfaceDark` (recherche) |
| Textes | `onLight`, `onLighter`, `onLightDeep`, `onDark`, `disabled` |
| États | `info`, `success`, `failure` |
| Divers | `barrier` (fond des popups), `border`, `purple`, `orange`, `transparent` |
| Page d'échange | `exchangeNightSkyTop`, `exchangeNightSky`, `exchangeDaySky`, `exchangeAngrySky`, `moonGlow`, `moonCrater`, `sunGlow` |

Les couleurs du domaine passent par des extensions, parce que le domaine ne connaît pas Flutter :

- `TagColorX.flutterColor` et `TagColorsX.flutterColors` (`tag_color_x.dart`) traduisent la clé sémantique `TagColor`
  d'un `Tag` en couleurs `AppColors` ;
- les couleurs d'une signature ou d'une réaction sont stockées en ARGB 32 bits (`colorArgb`), et converties avec
  `Color(colorArgb)`, `AppColors.primary` par défaut.

## Textes et polices

- `AppTextStyles` (`app_text_styles.dart`) : `label`, `textfield`, `contentMeta` (flair, âge), `contentTitle`,
  `contentPreview`.
- `AppTheme.light` utilise la police **Quicksand** partout. **DynaPuff** sert aux titres (splash, création de
  signature).
- `TextFontX` (`text_font_x.dart`) relie une `TextFont` du domaine (police d'une bulle de réaction ou d'une description)
  à une famille déclarée dans `pubspec.yaml`. Les noms des polices sont des noms propres, identiques dans toutes les
  langues : ils ne passent pas par les ARB, sauf la police par défaut.

## Valeurs et thème

- `AppValues` (`app_values.dart`) : `baseMargin` (16), marge de base des pages ; `fieldRadius` (16), arrondi des
  champs.
- `AppTheme.light` (`app_theme.dart`) : `ColorScheme` dérivé de `primary`, fond `background`, boutons `Elevated` roses
  et `Filled` sombres pleine largeur, cases à cocher roses, champs blancs arrondis avec un label toujours flottant (pour
  laisser voir l'exemple d'un champ vide).
- `appSystemUiOverlayStyle` (`app_system_ui.config.dart`) : la barre d'état, opaque, couleur du fond. Appliquée dans
  `main` ; la page d'échange la change et la rétablit en se fermant.

Il n'y a pas de thème sombre aujourd'hui.

## Icônes

`AppIcons` (`style/app_icons.dart`) est un enum : chaque valeur correspond au fichier `assets/icons/<nom>.svg`.
`AppIcon` (`widgets/icons/`) l'affiche avec `flutter_svg`.

```dart
const AppIcon(AppIcons.close, color: AppColors.onDark)
```

Pourquoi pas `Icon(Icons.close)` ? Les icônes sont dessinées pour l'app, avec un trait cohérent (grille de 24, trait de
2, extrémités arrondies, aucun remplissage), et `AppIcon` se comporte comme un `Icon` : il prend la couleur et la taille
du thème d'icônes (`IconButton`, `ListTile`, bouton désactivé). Quand il est forcé plus grand par son parent (le
`suffixIcon` d'un champ impose 48), il garde sa taille et se centre.

Une icône qui indique un sens (`arrowBack`, `undo`, `redo`…) est déclarée `isDirectional: true` : elle est retournée en
arabe (`matchTextDirection`).

### Ajouter une icône

1. Dessiner le SVG sur une grille de 24 × 24, trait de 2, `stroke-linecap="round"`, `stroke-linejoin="round"`, sans
   remplissage.
2. Le déposer dans `assets/icons/<nom>.svg`, en camelCase (`zoomIn.svg`). Le dossier entier est déjà déclaré dans
   `pubspec.yaml`.
3. Ajouter la valeur `<nom>` dans `AppIcons`, avec sa doc, à sa place alphabétique ; ajouter `(isDirectional: true)` si
   elle indique un sens.
4. L'afficher avec `AppIcon(AppIcons.<nom>)`.

La couleur du SVG n'a pas d'importance : `AppIcon` la remplace (`ColorFilter` en `srcIn`).

Deux icônes n'existent pas en SVG mais sont dessinées au `CustomPainter` : `AppBounceIcon` (rebond) et `AppBurstIcon`
(réaction). Voir [12-widgets-partages.md](12-widgets-partages.md#icônes-dessinées).

## Validators

`lib/application/validators/`, un validator par fichier. Chacun est une classe `const` qui étend `Validator<dynamic>`
et retourne une clé d'erreur, que le champ traduit dans `validationMessages`.

| Validator | Clé | Règle |
| --------- | --- | ----- |
| `NotEmptyValidator` | `required` | Non nul, non vide ; une liste vide compte comme vide |
| `FlairValidator` | `required` | Il reste un flair une fois la saisie normalisée (refuse `/` seul ou des espaces) |
| `PseudoValidator` | `pseudo` | `Signature.isValidPseudo` |
| `AvatarTextValidator` | `avatarText` | `Signature.isValidAvatarText` (pas de mot dans le bedbug) |
| `SignatureBioValidator` | `signatureBio` | `Signature.isValidBio` |
| `ReactionBubbleValidator` | `reactionBubble` | `Reaction.isValidBubble` |
| `SafeUrlValidator` | `safeUrl` | `SafeUrl.parse` : URL https sans piège, espaces ignorés |
| `SocialHandleValidator` | `socialHandle` | Identifiant valide sur le réseau donné à la création |
| `StorageLimitValidator` | `storageLimit` | Limite en Mo dans les bornes autorisées |
| `DecimalValidator`, `NotNegativeValidator`, `NoDigitsValidator`, `EmailFormatValidator`, `PasswordValidator` | — | Non utilisés aujourd'hui |

Deux principes :

- **Un validator délègue la règle au domaine.** La règle d'un pseudo vit dans `Signature.isValidPseudo`, une méthode
  statique pure : le formulaire et le use case appliquent exactement la même. Voir [../entites/](../entites/).
- **Un validator retourne `null` sur une valeur vide**, et laisse `NotEmptyValidator` dire qu'elle manque. Chaque
  message reste ainsi précis : « champ obligatoire » ou « pseudo invalide », jamais les deux.

```dart
late final _pseudoControl = FormControl<String>(
  value: widget.signature?.pseudo,
  validators: [const NotEmptyValidator(), const PseudoValidator()],
);
```

## Formateurs

`lib/application/formatters/` ne contient qu'`AvatarTextInputFormatter` : il ignore toute frappe qui ferait apparaître
un mot dans le bedbug. L'utilisateur ne peut pas écrire de mot, plutôt que d'en écrire un puis de se voir refuser
l'enregistrement. Il complète `AvatarTextValidator`, qui reste là pour un texte collé.

## Localisation

### Les fichiers

`lib/application/l10n/` contient un ARB par langue : `app_fr.arb` (modèle), `app_es.arb`, `app_it.arb`, `app_ar.arb`,
`app_zh.arb` (chinois simplifié). La configuration est dans `l10n.yaml` (`template-arb-file: app_fr.arb`), et le code
est généré dans `lib/application/l10n/generated/`, à ne jamais modifier à la main.

Le français est la langue de référence : c'est le seul ARB qui porte les `@clé` avec leur `description`, et c'est la
langue de repli.

```json
"createMediaCount": "{count}/{max} médias",
"@createMediaCount": {
  "description": "Nombre de médias ajoutés sur le maximum autorisé, sous le champ d'adresse du formulaire média",
  "placeholders": {
    "count": { "type": "int" },
    "max": { "type": "int" }
  }
},
```

### Ajouter un texte

1. Ajouter la clé et sa `@clé` (avec `description`, obligatoire) dans `app_fr.arb`.
2. Ajouter la traduction dans chacun des quatre autres ARB.
3. Lancer `flutter gen-l10n` (voir le [README](../../README.md)).

Nommage : camelCase, `<écran><Contexte>` (`homeEmptyList`, `createFlairHint`, `trustRulePublicSuffixError`). Un texte
générique garde un nom court sans préfixe (`close`, `retry`).

### Lire un texte

| Où | Comment |
| -- | ------- |
| Widget | `context.loc.homeEmptyList` (extension `BuildContextX` de `core/extensions/`), ou `AppLocalizations.of(context)!` |
| Notifier, provider | `ref.l10n.homeEmptyList` (extension `L10nRefX`) |

`ref.l10n` lit `appLocalizationsProvider`, que `AppRoot` met à jour après chaque frame avec les `AppLocalizations` du
contexte. C'est ce qui permet aux notifiers de retourner des messages d'erreur **déjà traduits**, dans la langue active.

### Ajouter une langue

1. Créer `app_<code>.arb` avec toutes les clés.
2. Ajouter le code à `LocaleNotifier.supportedCodes`.
3. Ajouter son nom, écrit dans sa propre langue, à `LocaleDisplayNameX.displayName`.
4. Lancer `flutter gen-l10n`.

## Rendu des dessins

`lib/application/drawing/` contient `DrawingRasterizer` (un `Drawing` vers une image) et `FloodFill` (le pot de
peinture). Ce sont des briques techniques partagées par l'éditeur et l'affichage des dessins, décrites dans
[05-dessin.md](05-dessin.md#le-rendu--applicationdrawing).

## Points ouverts

- `AppTheme.light` utilise `Colors.white` et `Colors.transparent` de Material, et non `AppColors`.
- `AppTextStyles` déclare ses styles en `static final` alors qu'ils pourraient être `const`.
