# Le journal des erreurs

Code : [`lib/infra/resources/error_log/error_log/`](../../lib/infra/resources/error_log/error_log/). Lecture et
écriture : [../repositories/](../repositories/).

## Le besoin

Les use cases ne lèvent jamais d'exception : toute erreur imprévue devient un échec typé, et l'utilisateur voit un
message générique (règle de [../../CLAUDE.md](../../CLAUDE.md)). C'est bien pour l'utilisateur, mais la cause réelle
serait perdue à la fermeture de l'app. Le journal la garde sur le téléphone, pour comprendre après coup.

Chaque use case et chaque service reçoit `ErrorLogRepository` et y enregistre l'erreur dans son `catch` final.
L'enregistrement ne lève jamais d'exception lui-même : un journal en panne ne doit pas aggraver la panne.

## `ErrorLog`

Fichier : [`error_log.entity.dart`](../../lib/infra/resources/error_log/error_log/error_log.entity.dart).

| Champ        | Type       | Sens                                     |
| ------------ | ---------- | ---------------------------------------- |
| `createdAt`  | `DateTime` | Moment de l'erreur                       |
| `source`     | `String`   | Nom du use case qui l'a attrapée         |
| `errorType`  | `String`   | Type de l'erreur                         |
| `message`    | `String`   | Description                              |
| `stackTrace` | `String`   | Pile d'appels                            |

Tout est en texte : l'erreur d'origine n'est pas sérialisable, et on veut seulement pouvoir la lire. Le journal ne
voyage jamais.

## La constante

[`error_log.config.dart`](../../lib/infra/resources/error_log/error_log/error_log.config.dart) : `maxErrorLogs` = 200.
Un téléphone qui échoue en boucle ne doit pas voir son journal grossir sans fin : au-delà, les plus anciennes traces
sont écartées.
