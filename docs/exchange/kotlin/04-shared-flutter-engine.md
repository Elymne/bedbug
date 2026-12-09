# `SharedFlutterEngine` : un seul Dart pour l'écran et le service

Fichier : `android/app/src/main/kotlin/com/example/bedbug/exchange/SharedFlutterEngine.kt`.

## Le problème

Un moteur Flutter, c'est ce qui exécute le code Dart : un isolate, sa mémoire, ses canaux. Il est indépendant de
l'écran : il peut tourner sans rien afficher.

Par défaut, `FlutterActivity` crée son moteur à l'ouverture et le détruit à la fermeture. Pour BedBug, c'est fatal :
la session d'échange, `PassiveExchangeNotifier` et la base SQLite ouverte par drift vivent dans ce moteur.

Créer un second moteur pour le service ne marche pas non plus. Deux moteurs, ce sont deux isolates Dart qui ouvriraient
le même fichier SQLite, chacun avec son propre état Riverpod, sans se coordonner : deux notifiers qui écrivent les
mêmes réglages, deux sessions possibles en même temps, des lectures périmées. Voir la base dans
[../../repositories/](../../repositories/).

## La solution

Un seul moteur par processus, créé au premier besoin et gardé dans `FlutterEngineCache` :

```kotlin
fun get(context: Context): FlutterEngine {
    val cache = FlutterEngineCache.getInstance()
    cache.get(ENGINE_ID)?.let { return it }

    val applicationContext = context.applicationContext
    val engine = FlutterEngine(applicationContext)
    // Avant `main()` : le code Dart peut utiliser les canaux dès ses premières lignes.
    ExchangeChannels.attach(engine, applicationContext)
    engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
    cache.put(ENGINE_ID, engine)
    return engine
}
```

| Détail | Pourquoi |
| ------------------------------------------- | ------------------------------------------------------------------------ |
| `FlutterEngineCache` | Singleton Flutter : garde une référence forte, le moteur vit autant que le processus |
| `ENGINE_ID = "bedbug"` | La clé du moteur dans ce cache |
| `context.applicationContext` | Ne jamais retenir une activité : elle serait gardée en mémoire après sa fermeture |
| `ExchangeChannels.attach` avant `main()` | Les canaux existent avant la première ligne de Dart |
| `DartEntrypoint.createDefault()` | Lance `main()` de `lib/main.dart`, comme une app normale |

## Qui l'appelle

| Appelant | Quand | Effet |
| ----------------------------------------- | -------------------------------------------- | ------------------------------------ |
| `MainActivity.provideFlutterEngine` | Ouverture de l'écran | Crée le moteur, ou reprend l'existant |
| `ExchangeService.onStartCommand` | Création de la radio, y compris à la relance | Garantit que `main()` a tourné |

Le premier arrivé crée le moteur, le second le retrouve dans le cache. En usage normal, c'est l'activité ; lors
d'une relance par Android, c'est le service, et aucun écran ne s'affiche.

Les deux appels ont lieu sur le thread principal, comme toute création de moteur Flutter l'exige : il n'y a donc pas
de course entre eux.

## Cycle de vie

```mermaid
stateDiagram-v2
    [*] --> Absent
    Absent --> Actif : get() — création, attach, main()
    Actif --> Actif : get() — retourné depuis le cache
    Actif --> Actif : MainActivity détruite (shouldDestroyEngineWithHost = false)
    Actif --> [*] : le processus meurt
```

Le moteur n'est jamais détruit explicitement : aucun code n'appelle `destroy()` ni ne le retire du cache. Il meurt
avec le processus, quand Android tue l'app.

## Conséquences pour le code Dart

- `main()` peut tourner **sans aucun écran**. Tout ce qui doit marcher en arrière-plan ne peut pas dépendre d'un
  widget. C'est pour ça que `main()` crée un `ProviderContainer` et lit lui-même `passiveExchangeNotifierProvider`
  avant `runApp` (voir [../../architecture/](../../architecture/)).
- `main()` ne tourne qu'**une fois par processus**. Rouvrir l'app ne relance rien : l'état Riverpod est conservé.
- Le moteur reste chargé en mémoire tant que le processus vit, même écran fermé. C'est le prix de l'échange en
  arrière-plan.

## À noter

Le commentaire de la classe parle encore de « fichiers Hive » : c'est un reste d'avant la migration vers drift. Le
raisonnement est le même avec SQLite.
