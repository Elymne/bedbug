# Le dessin : surface, éditeur, rendu

Code : `lib/application/screens/drawing_format/`, `lib/application/screens/drawing_editor/`,
`lib/application/screens/drawing_viewer/`, `lib/application/drawing/`, `lib/application/widgets/drawing/`,
`lib/application/notifiers/drawing_draft.notifier.dart`.

Routes : `/drawing-format`, `/drawing-editor`, `/drawing-viewer`.

Un dessin n'est pas une image : c'est une liste d'**opérations** (traits et remplissages) rejouées sur une surface de
taille fixe, avec une palette de 16 couleurs. C'est ce qui circule entre téléphones : quelques Ko au lieu d'un PNG. La
structure est décrite dans [../entites/](../entites/) (`Drawing`, `DrawingOperation`, `DrawingPoint`).

## Le parcours

```mermaid
sequenceDiagram
    participant Form as DrawingContentForm
    participant Draft as DrawingDraftNotifier
    participant Format as /drawing-format
    participant Editor as /drawing-editor

    Form->>Draft: brouillon en cours ?
    alt brouillon
        Draft-->>Form: Drawing
    else dessin déjà dans le formulaire
        Form->>Form: drawingControl.value
    else rien
        Form->>Format: push
        Format-->>Form: pop(Drawing vide à la surface choisie)
    end
    Form->>Editor: push(extra: dessin de départ)
    loop chaque modification
        Editor->>Draft: save(drawing)
    end
    Editor->>Draft: clear() (valider ou fermer)
    Editor-->>Form: pop(dessin validé) ou pop()
```

## Le choix de la surface

`DrawingFormatScreen` est un passage obligé avant l'éditeur : la surface fixe le repère de tous les traits, elle ne peut
plus changer une fois le dessin commencé.

L'utilisateur choisit une taille (`DrawingSize` : petite, moyenne, grande) et une orientation (`DrawingOrientation` :
paysage, portrait) avec des `ChoiceChip`. Un aperçu montre les proportions et les dimensions en points. Le bouton
Commencer renvoie `Drawing(size, orientation, palette: defaultDrawingPalette, operations: [])`.

Le formulaire est local à la page (deux `FormControl`, un `ReactiveFormConsumer` pour reconstruire l'aperçu).

## L'éditeur

### Ce que voit l'utilisateur

La surface prend tout l'écran, sur un fond gris comme dans un logiciel de dessin. Trois boutons flottent en haut :

- le **menu** (cerclé de la couleur en cours) : outils, tailles, calques, palette, rétablir, tout effacer, zoom 1,
  valider, fermer ;
- le **mode zoom** : un doigt déplace, deux doigts zooment, au lieu de dessiner ;
- **annuler**, le geste le plus fréquent.

Tout le reste est rangé dans le menu (une bottom sheet), pour laisser l'écran à la surface.

Outils (`DrawingTool`) : stylo, feutre, crayon, bombe, gomme, pot de peinture. Quatre tailles de pinceau. Trois
calques (`drawingLayerCount`), le calque du milieu par défaut : le fond reste libre pour les remplissages. Un tap sur
une couleur la choisit ; un appui long ouvre une roue chromatique et **remplace** la couleur dans la palette, ce qui
recolore tout ce qui l'utilise.

### Un écran, un état partagé

L'éditeur est l'exception prévue par [../../CLAUDE.md](../../CLAUDE.md) : un écran construit autour d'un état que
beaucoup de ses widgets modifient. Ses notifiers partagés vivent dans `screens/drawing_editor/notifiers/`.

Chaque ouverture de l'éditeur a son propre état. `DrawingEditorScreen` crée une fois un `DrawingEditorArgs`, passé à
tous ses widgets, et qui sert d'argument aux providers `family`. `DrawingEditorArgs` n'a pas d'égalité par valeur : deux
ouvertures sur le même dessin ne partagent pas leur historique.

### Quatre notifiers, quatre rythmes

| Notifier | Change… | Observé par |
| -------- | ------- | ----------- |
| `DrawingEditorNotifier(args)` | à chaque trait, annulation, changement d'outil | menu, palette, barre d'outils, annuler, valider (chacun avec `select`) |
| `DrawingCanvasZoomNotifier` | au rythme des doigts en mode zoom | `DrawingCanvasViewport`, boutons de zoom (`select`) |
| `DrawingLiveStrokeNotifier(args)` | à chaque mouvement du doigt | `DrawingLiveStroke` |
| `DrawingCanvasImageNotifier(args)` | à chaque nouvelle révision du dessin | `DrawingCanvasImage` |

Les séparer, c'est la règle « état métier et état d'interface ne se mélangent pas » appliquée au pixel près : le trait
qui suit le doigt ne redessine qu'une couche transparente, le zoom ne déplace que le cadre, et l'image complète n'est
recalculée qu'une fois le trait posé.

```mermaid
flowchart TD
    screen["DrawingEditorScreen (garde DrawingEditorArgs)"]
    screen --> canvas["DrawingCanvas"]
    screen --> menuButton["DrawingMenuButton"]
    screen --> zoomMode["DrawingZoomModeButton"]
    screen --> undo["DrawingUndoButton"]
    canvas --> viewport["DrawingCanvasViewport"]
    viewport --> image["DrawingCanvasImage"]
    viewport --> live["DrawingLiveStroke"]
    menuButton --> menu["DrawingEditorMenu (bottom sheet)"]
    menu --> history["DrawingHistoryButtons"]
    menu --> zoomReset["DrawingZoomResetButton"]
    menu --> done["DrawingDoneButton"]
    menu --> toolbar["DrawingToolbar"]
    menu --> palette["DrawingPalette"]

    canvas -. "watch (dimensions)" .-> editor["DrawingEditorNotifier"]
    menuButton -. "watch (couleur)" .-> editor
    undo -. "watch (past)" .-> editor
    history -. watch .-> editor
    done -. watch .-> editor
    toolbar -. "watch (tool)" .-> editor
    palette -. watch .-> editor
    viewport -. watch .-> zoom["DrawingCanvasZoomNotifier"]
    zoomMode -. "watch (isZoomMode)" .-> zoom
    zoomReset -. "watch (scale)" .-> zoom
    live -. watch .-> liveNotifier["DrawingLiveStrokeNotifier"]
    image -. watch .-> imageNotifier["DrawingCanvasImageNotifier"]

    imageNotifier -. "watch (revision)" .-> editor
    imageNotifier --> rasterizer["DrawingRasterizer"]
    liveNotifier -. listen .-> imageNotifier
    editor --> draft["DrawingDraftNotifier (global)"]
    draft --> saveDraft["SaveDrawingDraftUsecase"]
    draft --> getDraft["GetDrawingDraftUsecase"]
```

L'éditeur n'appelle aucun use case de contenu : le dessin validé est rendu à la page de création, qui le publie. Seul le
brouillon passe par des use cases.

### `DrawingEditorNotifier`

État (`DrawingEditorState`) :

| Champ | Rôle |
| ----- | ---- |
| `drawing` | Le dessin actuel |
| `tool` | `DrawingToolState` : outil, taille, couleur, calque |
| `past` | Dessins précédents, 100 au plus, pour annuler |
| `future` | Dessins annulés, pour rétablir |
| `revision` | Incrémenté à chaque changement du **dessin**, jamais de l'outil |

Actions : `addOperation`, `setPaletteColor`, `clear`, `undo`, `redo`, `setTool`, `setSize`, `setColor`, `setLayer`.

`addOperation` passe le dessin candidat à `Drawing.isValid` : un trait ou un remplissage qui ferait dépasser une limite
(points, traits, remplissages) est refusé **tout de suite**, et retourne `false`. La surface affiche alors une snackbar.
Le dessin publié est ainsi toujours accepté par les autres téléphones, qui appliquent les mêmes limites.

L'outil vit dans ce notifier plutôt qu'à part : la palette et le bouton du menu affichent la couleur choisie dans la
palette du dessin, et ne doivent observer qu'un notifier. Il reste hors de l'historique : changer d'outil ne s'annule
pas et n'est pas enregistré dans le brouillon.

Chaque changement du dessin est enregistré **aussitôt** comme brouillon (`_drawingDraftNotifier.save`). Si le système
ferme l'app pendant que l'utilisateur est ailleurs, il retrouve son dessin au dernier trait près.

### `DrawingLiveStrokeNotifier` et `DrawingCanvasImageNotifier`

Le tracé d'un trait se déroule ainsi :

1. `onPointerDown` : `start(...)` crée le trait avec une copie de l'outil et de la palette du moment, et une graine
   aléatoire (pour le grain du crayon et la bombe). Un pot de peinture ajoute directement un `DrawingFill`.
2. `onPointerMove` : `extend(...)` ajoute un point. Un autre doigt, un point identique ou un trait plein sont ignorés.
3. `onPointerUp` : `strokeToCommit` simplifie le trait (`Drawing.simplifyStroke`), `addOperation` l'ajoute au dessin,
   puis `commit(revision)` le marque comme ajouté.
4. `DrawingCanvasImageNotifier` observe `revision` (avec `select`) et recalcule l'image. Pendant le calcul, l'image
   précédente reste affichée.
5. Le notifier du trait écoute l'image et s'efface quand elle atteint la révision du trait.

L'étape 5 évite un clignotement : sans elle, le trait disparaîtrait de la couche du dessus avant d'apparaître dans
l'image.

Un seul doigt dessine à la fois. Un doigt posé hors de la surface ne commence rien ; un trait qui déborde longe le bord.

### `DrawingCanvasZoomNotifier`

L'écran entier sert de fenêtre, et la surface y est posée à sa taille zoomée (de ×0,25 à ×6). Dézoomée, elle rétrécit
au milieu ; zoomée, elle déborde. Les doigts ne peuvent pas à la fois dessiner et déplacer : le bouton de mode zoom
bascule entre les deux, en gardant le zoom.

`originIn(viewport, fitSize)` ramène toujours la position dans les limites : une surface plus petite que l'écran est
centrée, une plus grande le couvre toujours entièrement. La surface ne peut pas être perdue hors de l'écran.

### Quitter l'éditeur

Le menu se ferme avec une `DrawingEditorMenuAction` : `close` ou `done`. `DrawingMenuButton` efface alors le brouillon,
puis fait `context.pop()` (fermer) ou `context.pop(drawing)` (valider). Dans les deux cas, le brouillon n'a plus de
raison d'être. Le bouton Valider est grisé tant que le dessin est vide.

Le retour système, lui, garde le brouillon : la page de création le reprendra à la prochaine ouverture de l'éditeur.

## `DrawingDraftNotifier` (global)

`AsyncNotifier<Drawing?>`, partagé par la page de création (qui lit le brouillon avant d'ouvrir l'éditeur) et
l'éditeur (qui l'enregistre). Un brouillon illisible est perdu plutôt que de bloquer l'éditeur.

## Le rendu : `application/drawing/`

### `DrawingRasterizer`

Transforme un `Drawing` en `ui.Image`. Il vit dans `application` parce qu'il dépend de `dart:ui` et de
`perfect_freehand`.

- Les opérations sont rejouées dans l'ordre, **chaque calque sur sa propre image** : la gomme n'efface que son calque.
- Les traits consécutifs d'un calque sont dessinés ensemble, en une seule image, jusqu'au prochain remplissage.
- Les traits passent par `perfect_freehand`, qui donne la même forme pour les mêmes points sur tous les téléphones. Les
  points simplifiés sont resserrés avant (6 points d'écart au plus), sinon le lissage couperait les angles jusqu'à
  ouvrir un contour fermé.
- Le grain du crayon et les points de la bombe tirent leur hasard de la **graine** du trait : même dessin, même rendu.
- Les calques sont superposés sur un fond blanc.

`paintStroke(..., isPreview: true)` sert aussi au trait en cours : la gomme y est montrée comme un trait blanc
translucide, faute de calque à effacer.

doit donner la même zone sur tous les téléphones, et l'image affichée sans lissage donne aux dessins leur rendu
« pixel ».

### `FloodFill`

Un dessin vectoriel n'a pas de « zone fermée », seulement des traits qui se croisent. Le pot de peinture se calcule donc
sur l'image : `fillMask` part du pixel touché et s'étend aux voisins de même couleur, sur **l'image de tous les calques
superposés** (un contour tracé sur un calque délimite un remplissage posé sur un autre).

Deux détails pour éviter un liseré blanc autour des traits, dont les bords sont adoucis :

- une tolérance de couleur (`defaultFillTolerance = 96`, somme des écarts des quatre canaux) ;
- le masque est agrandi d'un pixel tout autour.

### Afficher un dessin hors de l'éditeur

`AppDrawingImage` (`widgets/drawing/`) affiche un dessin à ses proportions, sans lissage. Il observe
`drawingImageProvider`, un `FutureProvider.autoDispose.family` indexé par une `DrawingImageRequest`.

L'égalité d'une `DrawingImageRequest` ne compare que sa **clé** (l'identifiant du contenu, par exemple) : comparer deux
dessins reviendrait à comparer toutes leurs opérations. Le fil repasse sans cesse sur les mêmes dessins : l'image est
gardée tant qu'un widget l'affiche.

Conséquence : la clé doit changer dès que le dessin change. Dans le formulaire de création, la clé est
`'create-${drawing.hashCode}'`, pour que l'aperçu soit recalculé après chaque passage dans l'éditeur. La visionneuse
reprend la clé de la page d'origine, pour réutiliser l'image déjà calculée.

## Pour aller plus loin

- Les limites d'un dessin (`Drawing.isValid`) et sa simplification : [../entites/](../entites/).
- Le brouillon : `GetDrawingDraftUsecase`, `SaveDrawingDraftUsecase` dans [../usecases/](../usecases/).
