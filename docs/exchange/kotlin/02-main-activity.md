# `MainActivity` : l'écran, et rien d'autre que les permissions

Fichier : `android/app/src/main/kotlin/com/example/bedbug/MainActivity.kt`.

## Responsabilité

C'est l'unique activité de l'app. Elle affiche Flutter, comme toute `FlutterActivity`, avec deux différences :

1. elle n'a pas son propre moteur Flutter : elle emprunte le moteur partagé ;
2. elle tient le canal `bedbug/exchange/permissions`, parce qu'Android n'affiche une demande de permission que depuis
   une activité.

Elle ne sait rien de la radio ni du service. Fermer l'app détruit l'activité, et rien d'autre.

## Le moteur emprunté

```kotlin
override fun provideFlutterEngine(context: Context): FlutterEngine {
    return SharedFlutterEngine.get(context)
}

override fun shouldDestroyEngineWithHost(): Boolean {
    return false
}
```

| Méthode | Comportement par défaut de `FlutterActivity` | Ici |
| ------------------------------ | ------------------------------------------------ | -------------------------------------------------- |
| `provideFlutterEngine` | Retourne `null` : l'activité crée son moteur | Retourne le moteur partagé, créé au besoin |
| `shouldDestroyEngineWithHost` | Détruit le moteur avec l'activité | Ne le détruit jamais |

Sans ces deux méthodes, fermer l'app tuerait le code Dart, et donc la session d'échange en cours. Le pourquoi du moteur
partagé est détaillé dans [04-shared-flutter-engine.md](04-shared-flutter-engine.md).

Quand l'utilisateur rouvre l'app, une nouvelle `MainActivity` se rattache au même moteur : le Dart n'a jamais cessé de
tourner, l'état Riverpod est intact, l'écran se redessine simplement.

## Le canal des permissions

```kotlin
override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PERMISSIONS_CHANNEL).setMethodCallHandler { call, result ->
        if (call.method != "request") {
            result.notImplemented()
            return@setMethodCallHandler
        }
        requestExchangePermissions(result)
    }
}
```

`configureFlutterEngine` est appelé à chaque création de l'activité, avec le même moteur. Le gestionnaire est donc
remplacé à chaque fois par celui de l'activité courante : c'est toujours l'activité visible qui affiche la demande.

Les deux autres canaux, eux, sont branchés une seule fois par `SharedFlutterEngine`, parce qu'ils doivent fonctionner
sans écran ([05-exchange-channels.md](05-exchange-channels.md)).

### Le déroulé d'une demande

```mermaid
sequenceDiagram
    participant Dart as BlePeerLinkGateway
    participant Activity as MainActivity
    participant Android

    Dart->>Activity: request
    Activity->>Activity: ExchangePermissions.required() + POST_NOTIFICATIONS (13+)
    alt tout est déjà accordé
        Activity-->>Dart: true
    else il en manque
        Activity->>Activity: pendingPermissionResult = result
        Activity->>Android: requestPermissions(manquantes, 4242)
        Android->>Android: boîte de dialogue
        Android->>Activity: onRequestPermissionsResult(4242, …)
        Activity-->>Dart: ExchangePermissions.areGranted(this)
    end
```

La réponse ne regarde pas `grantResults` : elle revérifie toutes les permissions indispensables avec
`ExchangePermissions.areGranted`. C'est plus simple et plus juste, car seules les permissions manquantes ont été
demandées : celles déjà accordées n'apparaissent pas dans `grantResults`.

### La notification, demandée mais pas exigée

```kotlin
val requested = ExchangePermissions.required().toMutableList()
if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
    requested.add(Manifest.permission.POST_NOTIFICATIONS)
}
```

`POST_NOTIFICATIONS` est ajoutée à la demande, pour qu'une seule boîte de dialogue suffise, mais elle n'entre pas dans
la réponse. Refusée, le service tourne quand même : Android le garde au premier plan, seule la notification n'est pas
affichée. Bloquer l'échange pour un refus de notification serait disproportionné.

### Le code 4242

`PERMISSIONS_REQUEST_CODE` sert à reconnaître la réponse : `onRequestPermissionsResult` reçoit aussi les réponses des
plugins Flutter qui demanderaient leurs propres permissions. Une réponse avec un autre code est ignorée.

## Pourquoi la reprise automatique ne demande rien

Quand Android relance le service sans écran ([03-exchange-service.md](03-exchange-service.md)), aucune activité
n'existe, donc aucun gestionnaire n'est branché sur `bedbug/exchange/permissions`. Un appel à `request` échouerait
(`MissingPluginException` côté Dart).

C'est pour ça que `PassiveExchangeNotifier.build` appelle `StartPeerLinkUsecase` avec
`isPermissionRequested: false` : il saute la demande et laisse `ExchangeChannels.start` vérifier les permissions déjà
accordées. Seul un geste de l'utilisateur, l'écran étant ouvert, passe `isPermissionRequested: true`.

## Les erreurs

| Situation | Ce qui se passe |
| ----------------------------------------- | ----------------------------------------------------------------- |
| Méthode inconnue sur le canal | `notImplemented()` |
| Toutes les permissions déjà accordées | Réponse `true` immédiate, sans boîte de dialogue |
| L'utilisateur refuse | Réponse `false` : Dart affiche « L'échange a besoin de l'accès au Bluetooth. » |
| L'activité est détruite pendant la boîte de dialogue | La réponse en attente est perdue avec l'activité (voir ci-dessous) |

Le dernier cas est rare : le manifeste déclare la plupart des `configChanges`, donc une rotation ne recrée pas
l'activité. S'il se produisait, le `Future` Dart de `requestPermissions` ne se terminerait jamais, et le notifier
resterait en chargement jusqu'au prochain lancement.
