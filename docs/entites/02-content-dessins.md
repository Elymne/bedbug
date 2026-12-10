# Les dessins

Un `DrawingContent` contient un dessin fait dans l'app, au pinceau. Ce dessin n'est **pas une image** : c'est la
liste des gestes qui l'ont produit, rejoués à l'affichage. Ce document explique pourquoi, et décrit le value object
`Drawing`.

Code : [`lib/infra/resources/content/drawing/`](../../lib/infra/resources/content/drawing/). Rendu :
`lib/application/drawing/`. Brouillon : `DrawingDraftRepository` (voir [../repositories/](../repositories/)).

## Pourquoi des gestes plutôt qu'une image

| Besoin                                    | Ce que donnent les gestes                                               |
| ----------------------------------------- | ----------------------------------------------------------------------- |
| Rester léger en Bluetooth                 | Quelques Ko, même pour un grand dessin                                  |
| Ne pas diffuser n'importe quelle photo    | Impossible de confondre un dessin avec un fichier image                 |
| Ne jamais décoder un fichier piégé        | Le téléphone qui reçoit ne lit que des nombres, dont il vérifie chaque limite |
| Annuler                                   | Retirer la dernière opération                                           |
| Recolorer                                 | Une opération pointe vers une case de la palette, pas vers une couleur  |

Les limites sont choisies pour qu'une photo ne puisse pas être convertie en dessin : 16 couleurs seulement, quatre
tailles de pinceau, un nombre de points borné. Une photo a besoin de milliers de nuances ; avec 16, ce n'est plus
qu'une affiche grossière.

## Le modèle

```mermaid
classDiagram
    class Drawing {
        size : DrawingSize
        orientation : DrawingOrientation
        palette : List~int~
        operations : List~DrawingOperation~
        isValid(drawing)$
        isInside(point, drawing)$
        simplifyStroke(points, tolerance)$
    }
    class DrawingOperation {
        <<sealed>>
        layer
        colorIndex
    }
    class DrawingStroke {
        brush : DrawingBrush
        size
        seed
        points : List~DrawingPoint~
    }
    class DrawingFill {
        point : DrawingPoint
    }
    class DrawingPoint {
        x
        y
    }
    Drawing *-- DrawingOperation
    DrawingOperation <|-- DrawingStroke
    DrawingOperation <|-- DrawingFill
    DrawingStroke *-- DrawingPoint
    DrawingFill *-- DrawingPoint
    DrawingContent *-- Drawing
```

Tout vit dans [`drawing.value_object.dart`](../../lib/infra/resources/content/drawing/drawing.value_object.dart) :
seul `Drawing` étend `ValueObject`, les autres classes n'existent que comme morceaux de lui.

## `Drawing`

| Champ         | Type                     | Sens                                                       |
| ------------- | ------------------------ | ---------------------------------------------------------- |
| `size`        | `DrawingSize`            | Taille de la surface (moyenne par défaut)                  |
| `orientation` | `DrawingOrientation`     | Paysage ou portrait (paysage par défaut)                   |
| `palette`     | `List<int>`              | Exactement 16 couleurs ARGB opaques                        |
| `operations`  | `List<DrawingOperation>` | Traits et remplissages, dans l'ordre où ils sont rejoués   |

`Drawing.empty()` donne un dessin vide, moyen, en paysage, avec la palette par défaut.

### `DrawingOperation`

Classe scellée (`sealed`) : une opération est soit un trait, soit un remplissage, et un `switch` le vérifie à la
compilation.

| Champ        | Type  | Sens                                                                          |
| ------------ | ----- | ----------------------------------------------------------------------------- |
| `layer`      | `int` | Calque, de 0 (fond) à `drawingLayerCount - 1`                                 |
| `colorIndex` | `int` | Case de la palette. Changer cette case recolore tout ce qui a été tracé avec |

**`DrawingStroke`**, un trait de pinceau :

| Champ    | Type                 | Sens                                                                      |
| -------- | -------------------- | ------------------------------------------------------------------------- |
| `brush`  | `DrawingBrush`       | Pinceau                                                                   |
| `size`   | `int`                | Une taille parmi quatre, pas une épaisseur libre                          |
| `seed`   | `int`                | Graine du grain du crayon et des points de la bombe                       |
| `points` | `List<DrawingPoint>` | Points du tracé, au moins un                                              |

La `seed` est stockée pour que le grain aléatoire du crayon soit **le même sur tous les téléphones**.

**`DrawingFill`**, un pot de peinture : seul le point de départ est stocké, la zone est recalculée à l'affichage
d'après ce qui est déjà dessiné.

**`DrawingPoint`** : des coordonnées **entières** dans le repère du dessin, pas des pixels d'écran. Le dessin
s'affiche à l'identique partout et s'encode de façon compacte.

## Les règles statiques

### `Drawing.isValid(drawing)`

Un dessin reçu peut avoir été fabriqué à la main pour saturer le téléphone. Cette règle vérifie tout, et refuse le
dessin entier dès qu'une limite est dépassée, plutôt que d'essayer de le réparer :

- exactement `drawingPaletteSize` couleurs, toutes opaques ;
- au plus `maxDrawingOperations` opérations et `maxDrawingFills` remplissages ;
- un calque, une couleur, une taille de pinceau et une graine dans leurs bornes ;
- chaque trait entre 1 et `maxDrawingStrokePoints` points, `maxDrawingPoints` au total ;
- tous les points dans le repère (`Drawing.isInside`).

Elle sert à l'éditeur, à la sauvegarde, à la lecture du brouillon et à l'import.

### `Drawing.simplifyStroke(points, tolerance:)`

Le doigt envoie un point à chaque image, même en ligne droite : la plupart sont inutiles. Cette méthode applique
l'algorithme de Ramer-Douglas-Peucker : un point n'est gardé que s'il s'écarte de plus de `tolerance` de la droite
entre ses voisins gardés. Le dessin s'allège, et laisse plus de marge sous les limites de points.

## L'extension

[`drawing.extension.dart`](../../lib/infra/resources/content/drawing/drawing.extension.dart) :
`DrawingDimensionsExtension` donne `width` et `height` du repère. C'est une extension plutôt qu'un champ, parce que le
repère découle toujours de la taille et de l'orientation et ne doit jamais pouvoir les contredire.

## Les enums

| Enum                 | Valeurs                                                    | Sens                                                 |
| -------------------- | ---------------------------------------------------------- | ---------------------------------------------------- |
| `DrawingSize`        | `small` 768 × 576, `medium` 1024 × 768, `large` 1536 × 1152 | Surface, toujours en 4:3                              |
| `DrawingOrientation` | `landscape`, `portrait`                                    | Quel côté est le plus long                           |
| `DrawingBrush`       | `pen`, `marker`, `pencil`, `spray`, `eraser`               | Stylo, feutre semi-transparent, crayon granuleux, bombe, gomme |

Les pinceaux gardent le même diamètre quelle que soit la taille : une grande surface laisse plus de place aux détails,
qu'on dessine en zoomant. Chaque enum a un entier stable et un `fromValue` qui rend `null` sur une valeur inconnue (le
dessin est alors refusé).

## Les constantes

[`drawing.config.dart`](../../lib/infra/resources/content/drawing/drawing.config.dart).

| Constante                 | Valeur     | Sens                                                         |
| ------------------------- | ---------- | ------------------------------------------------------------ |
| `drawingLayerCount`       | 3          | Calques                                                      |
| `drawingBrushSizeCount`   | 4          | Tailles de pinceau                                           |
| `drawingPaletteSize`      | 16         | Couleurs, le verrou principal contre une photo convertie     |
| `maxDrawingOperations`    | 500        | Opérations                                                   |
| `maxDrawingFills`         | 50         | Remplissages, chacun coûte un calcul de zone à l'affichage   |
| `maxDrawingStrokePoints`  | 1000       | Points d'un trait                                            |
| `maxDrawingPoints`        | 20 000     | Points d'un dessin                                           |
| `maxDrawingSeed`          | 2³² − 1    | Graine sur 32 bits                                           |
| `defaultDrawingPalette`   | 16 couleurs | Palette d'un nouveau dessin                                 |
| `defaultStrokeTolerance`  | 1,5        | Tolérance de `simplifyStroke`, invisible une fois lissé      |

## Le stockage

Un `Drawing` est encodé en binaire par `DrawingBinaryCodec`
([`drawing.codec.binary.dart`](../../lib/infra/resources/content/drawing/drawing.codec.binary.dart)), pour la base
comme pour l'envoi à un pair (`exchange_codec.gateway.json_zlib.dart` l'utilise aussi) : un en-tête
`BBD` et une version, puis les points en écarts avec le précédent, en entiers de taille variable. Un tracé au doigt
avance par petits pas : la plupart des points tiennent sur deux octets. La version 1 du format, sans taille ni
orientation, se lit encore comme un dessin moyen en paysage.

Le même `Drawing` sert à deux endroits :

- dans la colonne `drawing_data` d'un contenu dessiné ;
- dans la table `drawing_drafts`, une ligne unique qui garde le dessin en cours d'édition.
