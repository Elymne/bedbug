# Manifeste et Gradle : ce qu'Android doit savoir avant de lancer l'app

Fichiers : `android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`,
`android/app/src/main/res/values/strings.xml`.

Avant même la première ligne de Kotlin, Android lit le manifeste : il y apprend quelles permissions l'app peut
demander, quel service elle peut lancer, et sur quels téléphones elle peut s'installer. Une erreur ici ne se voit pas à
la compilation, mais à l'exécution, souvent sur une seule version d'Android.

## Les versions d'Android visées

```kotlin
// API 29 : canaux L2CAP (BLE).
minSdk = 29
targetSdk = flutter.targetSdkVersion
```

| Réglage | Valeur | Pourquoi |
| ----------------- | --------------------------- | ------------------------------------------------------------------------- |
| `minSdk` | 29 (Android 10) | `listenUsingInsecureL2capChannel` et `createInsecureL2capChannel` y apparaissent |
| `targetSdk` | Celui de Flutter | Suit la version de Flutter utilisée, rien n'est figé dans le projet |
| `applicationId` | `fr.bedbug` | Identifiant Play Store, définitif |
| `namespace` | `com.example.bedbug` | Nom de package du Kotlin, d'où le chemin `com/example/bedbug/` |

Sans L2CAP, il n'y a pas de transport : avant Android 10, seul GATT existe, et le repli GATT n'est pas écrit (voir
[03-connexion.md](../03-connexion.md)). C'est la seule raison de ce `minSdk`, et elle suffit : l'app ne s'installe
pas sur un téléphone où elle ne pourrait pas échanger.

## Le matériel exigé

```xml
<uses-feature android:name="android.hardware.bluetooth_le" android:required="true"/>
```

`required="true"` : le Play Store ne propose pas l'app aux téléphones sans BLE. Sans cette ligne, l'utilisateur
installerait une app dont la fonction centrale ne marche pas, et `ExchangeChannels.start` répondrait `unavailable`.

## Les permissions, selon la version d'Android

Android 12 (API 31) a refondu les permissions Bluetooth. Le manifeste déclare donc les deux générations, et
`maxSdkVersion` borne les anciennes pour qu'elles disparaissent sur les téléphones récents.

| Permission | Versions | Type | Pourquoi |
| ---------------------------------------- | ------------- | ----------------- | ------------------------------------------------------------ |
| `BLUETOOTH_SCAN` (`neverForLocation`) | 12 et plus | Demandée | Scanner les annonces BedBug |
| `BLUETOOTH_ADVERTISE` | 12 et plus | Demandée | Diffuser sa propre annonce |
| `BLUETOOTH_CONNECT` | 12 et plus | Demandée | Ouvrir les canaux L2CAP et la connexion GATT, lire l'adresse du pair |
| `BLUETOOTH` | 10 et 11 | Accordée d'office | Ancienne permission Bluetooth de base |
| `BLUETOOTH_ADMIN` | 10 et 11 | Accordée d'office | Ancienne permission pour scanner et annoncer |
| `ACCESS_FINE_LOCATION` | 10 et 11 | Demandée | Android exige la localisation précise pour scanner en BLE |
| `FOREGROUND_SERVICE` | Toutes | Accordée d'office | Lancer un service de premier plan |
| `FOREGROUND_SERVICE_CONNECTED_DEVICE` | 14 et plus | Accordée d'office | Le type `connectedDevice` du service |
| `POST_NOTIFICATIONS` | 13 et plus | Demandée, facultative | Afficher la notification permanente |
| `WAKE_LOCK` | Toutes | Accordée d'office | Garder le processeur éveillé pendant un échange |

« Demandée » veut dire qu'une boîte de dialogue s'affiche : c'est `MainActivity` qui s'en charge
([02-main-activity.md](02-main-activity.md)), à partir de la liste d'`ExchangePermissions`
([06-exchange-permissions.md](06-exchange-permissions.md)).

### `neverForLocation`

```xml
<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation"/>
```

Sans ce drapeau, Android considère qu'un scan Bluetooth peut servir à localiser l'utilisateur, et filtre certains
résultats. Le drapeau promet le contraire : BedBug ne cherche que d'autres BedBug, jamais une balise. En échange,
Android 12 et plus n'exige plus la localisation pour scanner.

Ce drapeau a une limite : il interdit aussi de déduire une position des résultats. C'est cohérent avec le projet, qui
ne localise personne.

### Android 10 et 11 : la localisation

Sur ces versions, le scan BLE ne remonte rien sans `ACCESS_FINE_LOCATION`, et rien non plus si la localisation est
désactivée dans les réglages du téléphone. Le code vérifie la permission, mais pas le réglage : sur ces téléphones,
l'utilisateur doit activer la localisation lui-même (voir [06-tests-et-pannes.md](../06-tests-et-pannes.md)).

### Android 14 : le type du service

Depuis Android 14, un service de premier plan de type `connectedDevice` exige, en plus de
`FOREGROUND_SERVICE_CONNECTED_DEVICE`, qu'une permission Bluetooth comme `BLUETOOTH_CONNECT` soit déjà accordée au
moment de `startForeground`. C'est garanti par l'ordre des appels : `ExchangeChannels.start` vérifie
`ExchangePermissions.areGranted` avant de lancer le service.

## Le service

```xml
<!-- Échange de contenus en arrière-plan : voir docs/exchange/01-android.md. -->
<service
    android:name=".exchange.ExchangeService"
    android:exported="false"
    android:foregroundServiceType="connectedDevice"/>
```

| Attribut | Pourquoi |
| -------------------------------------------- | ------------------------------------------------------------------------- |
| `exported="false"` | Aucune autre app ne peut le lancer ou l'arrêter |
| `foregroundServiceType="connectedDevice"` | Déclare l'usage : communiquer avec un appareil proche |

Le type doit être le même dans le manifeste et dans l'appel
`startForeground(…, FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)`.
`connectedDevice` est le type prévu par Android pour le Bluetooth : un type comme `dataSync` serait limité en durée
sur les versions récentes, alors que l'échange tourne sans fin.

## L'activité

`MainActivity` est déclarée en `launchMode="singleTop"` : un appui sur la notification, qui lance l'intent de
démarrage de l'app, réutilise l'activité déjà au sommet au lieu d'en empiler une seconde.

## Les textes de la notification

Ils sont dans `res/values/strings.xml`, et non dans les ARB de Flutter : la notification est construite en Kotlin, sans
passer par Dart, et doit pouvoir s'afficher même quand aucun code Dart n'a encore tourné.

| Clé | Texte |
| -------------------------------- | ------------------------------------------------------------- |
| `exchange_notification_channel` | Échange de contenus |
| `exchange_notification_title` | BedBug échange autour de vous |
| `exchange_notification_text` | Les contenus circulent avec les téléphones à proximité. |
| `exchange_notification_stop` | Arrêter |

Ils ne sont qu'en français : il n'y a pas de dossier `values-en/`, alors que l'app Flutter, elle, est traduite.

L'icône de la notification est `res/drawable-*/ic_notification.png`, déclinée par densité d'écran.
