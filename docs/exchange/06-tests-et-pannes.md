# Tests et pannes

## Les tests automatisés

| Fichier | Ce qu'il vérifie |
| ---------------------------------------------- | ---------------------------------------------------- |
| `test/unit/exchange_frame_test.dart` | Format des trames, découpage quelconque |
| `test/unit/exchange_codec_test.dart` | Aller-retour des messages, champs qui ne voyagent pas, compression, versions, « zip bomb » |
| `test/unit/ble_peer_link_gateway_test.dart` | Le pont Dart, avec des canaux simulés |
| `test/unit/start_peer_link_usecase_test.dart` | Démarrage, permissions, reprise |
| `test/widget/exchange_screen_test.dart` | La page, le bedbug, l'icône du menu, le choix enregistré, l'arrêt par la notification |
| `test/widget/exchange_logs_screen_test.dart` | La page du journal des échanges |
| `test/integration/exchange_usecases_test.dart` | Offre, demande, lot, import |
| `test/integration/exchange_usecases_limits_test.dart` | Limites et valeurs falsifiées |
| `test/integration/exchange_session_test.dart` | Deux appareils simulés, pair hostile, coupures |
| `test/integration/exchange_network_test.dart` | 10 appareils en parallèle |
| `test/integration/exchange_logs_usecases_test.dart` | Journal : relecture, ordre, limite de 300 traces |
| `test/integration/storage_limit_usecases_test.dart` | Nettoyage du stockage, ordre de suppression |
| `test/widget/storage_section_test.dart` | Choix de la limite dans les paramètres |

Les sessions simulées passent par `test/helpers/in_memory_exchange_transport_gateway.dart`, un
`ExchangeTransportGateway` en mémoire : c'est ce que permet le contrat du transport, qui ne sait rien de la radio.

`exchange_network_test.dart` donne à chaque appareil ses vrais use cases et sa propre base SQLite en mémoire, et les
fait se rencontrer par paires, en vagues parallèles. Il vérifie que tout le monde finit par tout posséder, sans
doublon, y compris avec 50 % de connexions coupées.

**Ce que les tests ne couvrent pas** : tout le Kotlin. Le scan, l'annonce, L2CAP, le service, la notification et les
délais avant de recontacter un pair ne se vérifient que sur de vrais téléphones. Le pont n'est testé que du côté Dart.

## Tester sur deux téléphones

1. Installer l'app sur les deux, Bluetooth activé. Sur Android 10 et 11, activer aussi la localisation.
2. Créer un contenu différent sur chacun.
3. Ouvrir l'onglet Échange sur les deux, toucher le bedbug pour le réveiller, et accepter les permissions.
4. Poser les téléphones côte à côte. Compter quelques secondes.
5. Regarder Paramètres > Statistiques d'échange, puis tirer le fil d'accueil vers le bas.

Pour relancer un essai sans attendre les 10 minutes, endormir puis réveiller le bedbug : l'arrêt du service vide la
table des délais, et la nouvelle radio tire un nouvel identifiant.

Pour repartir d'un téléphone vierge, vider les données de l'app dans les réglages Android.

## Le journal des échanges

Paramètres > Debug > Journal des échanges garde les 300 dernières rencontres (`maxExchangeLogs`), sans ordinateur et
même après un redémarrage de l'app. C'est le premier endroit où regarder.

| Ligne du journal | Ce qu'elle veut dire |
| ---------------------------------- | -------------------------------------------------- |
| Échange réussi | Durée, octets, contenus reçus et écartés, réactions |
| Échec, avec « Arrêté en attendant » | La session a commencé : la trame citée n'est jamais arrivée |
| Connexion impossible | Le pair a été vu, le canal L2CAP n'a pas pu s'ouvrir (`connectionFailed`) |
| Pair ignoré : échange trop récent | Le délai de 10 minutes est en cours. Noté une fois par délai (`peerDelayed`) |
| Rien du tout | Personne n'a été vu, ou ce téléphone attendait d'être appelé |

Seul l'appelant note « Pair ignoré » et « Connexion impossible » : l'autre téléphone ne sait rien d'une tentative
qui n'aboutit pas. Il faut donc regarder le journal des deux téléphones.

Le pair est désigné par son adresse Bluetooth, renouvelée régulièrement : le même téléphone peut apparaître sous
plusieurs adresses. Le journal reste sur l'appareil et ne voyage jamais.

## Lire les compteurs

Ils sont dans Paramètres > Statistiques d'échange (`ExchangeStatsSection`), et repartent de zéro au redémarrage de
l'app.

| Ce que tu vois | Ce que ça veut dire |
| ---------------------------------------------- | -------------------------------------------------- |
| Réussis et contenus reçus augmentent | Le transfert marche |
| Réussis augmente, contenus reçus reste à 0 | Connexion et protocole OK, rien de nouveau à recevoir |
| Échoués augmente | L'échange se coupe : voir la console Flutter, `Échange interrompu : …` |
| Tout reste à 0 | Les téléphones ne se trouvent pas ou ne se connectent pas |

## Où regarder

```text
adb logcat -s ExchangeRadio BleDiscovery LinkTuner ExchangeService ExchangeChannels
```

Ces cinq étiquettes sont les `TAG` des classes Kotlin. Tous les messages existants :

| Étiquette | Message | Piste |
| ------------------ | ---------------------------------------------------- | --------------------------------------------------------- |
| `BleDiscovery` | `Filtrage par la puce Bluetooth : true` ou `false` | Information : `false` veut dire plus de réveils, plus de batterie |
| `BleDiscovery` | `Annonce impossible, code …` | Trop d'annonces sur le téléphone, ou Bluetooth instable |
| `BleDiscovery` | `Annonce BLE indisponible` | Bluetooth coupé à l'instant, ou matériel sans annonce |
| `BleDiscovery` | `Scan impossible, code …` | Trop de scans pour l'app, ou erreur interne de la pile |
| `BleDiscovery` | `Scan BLE indisponible` | Bluetooth coupé à l'instant |
| `ExchangeRadio` | `Serveur L2CAP impossible` | Le serveur n'a pas pu s'ouvrir au démarrage |
| `ExchangeRadio` | `Serveur L2CAP interrompu` | Le Bluetooth a été coupé |
| `ExchangeRadio` | `Canal L2CAP impossible` | Le socket vers le pair n'a pas pu être créé |
| `ExchangeRadio` | `Connexion L2CAP impossible` | Pair parti, ou téléphone qui gère mal L2CAP |
| `LinkTuner` | `PHY envoi …, réception …, statut …` | `2` : PHY 2M active ; `1` : le lien est resté lent |
| `LinkTuner` | `Pas de réponse PHY sous 3 s, échange lancé quand même` | Le pair ne gère pas la PHY 2M, ou la connexion GATT a traîné |
| `ExchangeService` | `Passage au premier plan refusé` | Android a refusé la relance en arrière-plan |
| `ExchangeChannels` | `Service d'échange refusé par Android` | `start` appelé alors que l'app n'était pas à l'écran |

Et les symptômes sans message :

| Symptôme | Piste |
| --------------------------------------- | -------------------------------------------------- |
| Le bedbug se rendort tout seul | Bouton « Arrêter », Bluetooth coupé, ou relance refusée |
| Rien n'est jamais vu, Android 10 ou 11 | La localisation du téléphone est désactivée |
| Le scan s'arrête sans message | Android ignore les scans d'une app qui en démarre trop : regarder `adb logcat` sans filtre |
| Échange trouvé, mais très lent | La découverte n'a pas été coupée, ou le lien n'a pas eu la PHY 2M (`LinkTuner`) |
| Un contenu n'apparaît pas | Tirer le fil vers le bas, puis parcourir la liste : son rang dépend de `displayScore` |
| Un contenu reçu disparaît | Limite de stockage atteinte (il était parmi les plus faibles `survivalScore`), ou domaine absent des listes |

## Limites connues

- Pas de repli GATT : un téléphone dont le L2CAP échoue n'échange pas.
- L'échange ne redémarre pas après un redémarrage du téléphone, seulement à l'ouverture de l'app : il n'y a pas de
  récepteur `BOOT_COMPLETED`.
- Si Android relance le service alors que le réglage enregistré dit « coupé », le service tourne sans que Dart
  l'écoute : il refuse toutes les connexions, et la notification reste affichée. Ce cas ne devrait pas arriver,
  l'arrêt du service précédant l'enregistrement du choix, mais rien ne le corrige s'il arrive.
- La localisation désactivée sur Android 10 et 11 n'est pas détectée : l'échange démarre, mais ne voit personne.
- La consommation de batterie, le comportement sous Doze et à 5-10 m n'ont pas été mesurés. Aucune exemption
  d'optimisation de batterie n'est demandée.
- Les compteurs des statistiques d'échange repartent de zéro au redémarrage de l'app.
- La home ne se recharge pas d'elle-même après une réception ou un nettoyage : un contenu supprimé reste affiché jusqu'au
  prochain rechargement.
- Le comportement face à plus de deux vrais téléphones n'a pas été observé.
- Les textes de la notification ne sont qu'en français.
- iOS n'est pas pris en charge : aucun code natif, et `main()` refuse de démarrer hors d'Android
  ([kotlin/README.md](kotlin/README.md)).
- Les contenus voyagent en clair : `Keychain` n'est pas branché.
