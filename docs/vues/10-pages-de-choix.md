# Les pages de choix

Code : `lib/application/screens/tag_picker/`, `lib/application/screens/select_options/`,
`lib/application/screens/avatar_picker/`, `lib/application/widgets/fields/app_select_box.widget.dart`.

Routes : `/tag-picker`, `/select-options`, `/avatar-picker`, `/reaction-picker`.

## Le principe commun

Une page de choix s'ouvre avec un `push` typé, laisse l'utilisateur choisir, et se ferme avec `context.pop(valeur)`.
L'appelant attend la valeur ; `null` veut dire « revenu sans choisir », et rien ne change.

```mermaid
sequenceDiagram
    participant Field as Champ appelant
    participant Picker as Page de choix
    Field->>Picker: context.push<T>(chemin, extra: valeur actuelle)
    Picker-->>Field: context.pop(valeur) ou pop()
    Field->>Field: control.value = valeur (si non nulle)
```

Pourquoi des pages plutôt que des menus déroulants ou des nuages de puces dans le formulaire ? Les catalogues
grandissent (tags, bedbugs, réseaux), et une page laisse la place à une ligne entière par élément, à un filtre, à une
animation. Le formulaire, lui, ne garde qu'un résumé.

Aucune de ces pages n'appelle de use case : elles travaillent sur des catalogues connus de l'app (`Tag.values`,
`kaomojiCatalog`) ou sur les options que l'appelant leur passe.

## Les tags : `TagPickerScreen`

Ouverte par `TagSelectBox` sur la page de création, avec les tags déjà choisis en `extra` (`List<Tag>`).

- Une ligne par tag de `Tag.values`, teintée du dégradé du tag (`tag.flutterColors`), plus lisible qu'une pastille.
- Un tap ajoute ou retire le tag. L'ordre de la sélection suit l'ordre des taps.
- La sélection est un `FormControl<List<Tag>>` local, reconstruit avec `ReactiveValueListenableBuilder`.
- La bordure d'une tuile est toujours présente, transparente hors sélection : la tuile ne bouge pas d'un pixel quand on
  la coche.

Le bouton retour de l'en-tête **et** le retour système renvoient la sélection. Sans le `PopScope`, le geste système
renverrait `null` et les choix faits sur la page seraient perdus :

```dart
PopScope<List<Tag>>(
  canPop: false,
  onPopInvokedWithResult: (isPopped, result) {
    if (isPopped) {
      return;
    }
    context.pop(_tagsControl.value);
  },
  // …
)
```

`_toggleTag` relit la sélection au moment de l'appel plutôt que celle du dernier rebuild : deux taps rapprochés
s'accumulent au lieu de s'écraser.

## Une liste filtrable : `SelectOptionsScreen` et `AppSelectBox`

`AppSelectBox<T>` (`widgets/fields/`) est un champ de sélection piloté par un `FormControl<T>`. Il affiche l'option
choisie et, au tap, ouvre `/select-options` avec un `SelectOptionsParams(label, options, selectedValue)`.

Utilisé aujourd'hui par :

- `SocialLinksEditor`, pour choisir un réseau (`AppSelectBox<SocialNetwork>`) ;
- `AppTextFontSelector`, pour choisir une police (`AppSelectBox<TextFont>`), chaque nom écrit dans sa police.

Les options sont des `AppSelectOption<T>` : une valeur, un libellé, et un style optionnel.

`SelectOptionsScreen` porte un champ de filtrage (un `FormControl<String>` local) et la liste, `SelectOptionsList`, qui
observe `SelectOptionsListNotifier`.

```mermaid
flowchart TD
    screen["SelectOptionsScreen"]
    screen --> filter["ReactiveTextField (filtre)"]
    screen --> list["SelectOptionsList"]
    filter -. "read: updateInput" .-> notifier["SelectOptionsListNotifier"]
    list -. watch .-> notifier
```

`SelectOptionsListNotifier` est un `Notifier<String>` `autoDispose` qui porte le filtre appliqué, en minuscules et sans
espaces de bordure. Il n'applique la saisie qu'après 300 ms sans frappe (`Timer` annulé à chaque frappe, et dans
`ref.onDispose`) : la liste ne se recompose pas à chaque lettre, et le champ ne se reconstruit jamais.

## Les bedbugs : `AvatarPickerScreen`

Une seule page pour deux usages, seul le titre change :

| Route | Titre | Ouverte par |
| ----- | ----- | ----------- |
| `/avatar-picker` | `avatarPickerTitle` | `AppSignatureForm` (création de signature et paramètres) |
| `/reaction-picker` | `reactionPickerTitle` | `ReactionComposerSheet` |

`/avatar-picker` est déclarée au premier niveau, et non sous `/settings` : le formulaire de signature l'ouvre aussi
depuis la création de signature, qui ne doit pas empiler la page des paramètres.

La page renvoie les **frames** du bedbug choisi (`List<String>`). Un bedbug d'une frame est fixe ; avec plusieurs, il
les affiche tour à tour, et la ligne porte la mention « animé ». Répéter une frame la fait durer plus longtemps.

Le catalogue est `kaomojiCatalog` (`avatar_picker.config.dart`), rangé par `KaomojiCategory` (joie, amour, timidité,
tristesse, colère, peur, surprise, flemme, salutations, câlins, sommeil, victoire, danse, tables renversées, chats,
ours, autres animaux). Les titres des catégories sont traduits à l'affichage.

Pourquoi un catalogue choisi à la main ? Les bases trouvables en ligne comptent des milliers d'entrées redondantes, et
beaucoup utilisent des caractères absents des polices Android, qui s'afficheraient en carrés vides. Ici, chaque entrée
tient dans la limite de longueur d'un bedbug et n'utilise que des caractères courants.

Une liste plutôt qu'une grille : chaque bedbug a sa ligne, assez large pour qu'une animation se joue sans bousculer ses
voisins.

## La surface d'un dessin

`/drawing-format` suit le même principe (elle renvoie un `Drawing` vide), mais fait partie du parcours de dessin : voir
[05-dessin.md](05-dessin.md#le-choix-de-la-surface).
