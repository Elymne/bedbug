# `ExchangePermissions` : la liste des permissions indispensables

Fichier : `android/app/src/main/kotlin/com/example/bedbug/exchange/ExchangePermissions.kt`.

## Responsabilité

Dire, pour le téléphone courant, quelles permissions l'échange ne peut pas fonctionner sans, et si elles sont
accordées. Un `object` sans état, avec deux fonctions.

Cette liste vit à un seul endroit parce que deux classes en ont besoin, à deux moments :

| Appelant | Fonction | Pour quoi faire |
| ------------------------------------ | ------------- | ------------------------------------------------------------ |
| `MainActivity` | `required()` | Savoir quoi demander à l'utilisateur |
| `MainActivity` | `areGranted()` | Répondre à Dart après la boîte de dialogue |
| `ExchangeChannels.start` | `areGranted()` | Refuser de démarrer sans elles (`permissionDenied`) |

Si les deux listes divergeaient, l'app pourrait demander une permission, puis refuser de démarrer faute d'une autre.

## La liste, selon la version d'Android

```kotlin
fun required(): List<String> {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        return listOf(
            Manifest.permission.BLUETOOTH_SCAN,
            Manifest.permission.BLUETOOTH_ADVERTISE,
            Manifest.permission.BLUETOOTH_CONNECT,
        )
    }
    return listOf(Manifest.permission.ACCESS_FINE_LOCATION)
}
```

| Android | Permissions indispensables |
| ------------------- | ------------------------------------------------------------- |
| 12 et plus (API 31+) | `BLUETOOTH_SCAN`, `BLUETOOTH_ADVERTISE`, `BLUETOOTH_CONNECT` |
| 10 et 11 (API 29, 30) | `ACCESS_FINE_LOCATION` |

Sur Android 10 et 11, `BLUETOOTH` et `BLUETOOTH_ADMIN` sont aussi nécessaires, mais ce sont des permissions
« normales » : accordées à l'installation, sans boîte de dialogue. Inutile de les vérifier.

`POST_NOTIFICATIONS` n'est volontairement pas dans la liste : elle est demandée en même temps par `MainActivity`,
mais l'échange marche sans elle ([02-main-activity.md](02-main-activity.md)).

## Ce qui n'est pas vérifié

Sur Android 10 et 11, le scan BLE ne remonte rien si la **localisation du téléphone** est désactivée, même avec la
permission. `ExchangePermissions` ne le vérifie pas, et `ExchangeChannels.start` non plus : l'échange démarre, mais ne
voit personne. C'est une piste à garder en tête sur ces versions ([06-tests-et-pannes.md](../06-tests-et-pannes.md)).

Les classes qui utilisent le Bluetooth (`ExchangeRadio`, `BleDiscovery`, `PeerConnection`, `LinkTuner`) portent
`@SuppressLint("MissingPermission")` : le lint d'Android ne peut pas savoir que les permissions ont été vérifiées
avant le démarrage du service. Si l'utilisateur retire une permission pendant que le service tourne, Android tue le
processus, ce qui évite d'avoir à gérer une `SecurityException` au milieu d'un échange.
