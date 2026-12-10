# Le parcours d'une action

Ce document suit une action réelle de bout en bout : publier un contenu texte depuis la page de création. On traverse
toutes les couches, du bouton jusqu'à la ligne écrite dans SQLite, puis on remonte avec le résultat.

Un second exemple, plus court, montre une action qui passe par un service : supprimer son propre post.

## Publier un contenu : la vue d'ensemble

```mermaid
sequenceDiagram
  actor User as Utilisateur
  participant Button as CreatePublishButton
  participant Form as CreateFormNotifier
  participant Pub as CreatePublishingNotifier
  participant UC as SaveContentUsecase
  participant Img as UploadedImageRepository
  participant Repo as DriftContentRepository
  participant DB as AppDatabase (SQLite)

  User->>Button: appuie sur « Publier »
  Button->>Form: publish()
  Form->>Form: isPublishable ? sinon markAllAsTouched
  Form->>Form: _buildTextContent(flair)
  Form->>Pub: publish(content)
  Pub->>Pub: state = AsyncLoading (écran de chargement)
  Pub->>UC: call(SaveContentParams)
  UC->>UC: Content.sizeInBytesOf(content)
  UC->>Img: attachToContent(ids, contentId, now)
  Img->>DB: UPDATE uploaded_images (rien si aucune photo)
  UC->>Repo: addOne(content)
  Repo->>DB: guardDrift → INSERT … ON CONFLICT DO UPDATE
  DB-->>Repo: ok
  Repo-->>UC: Content
  UC-->>Pub: Right(content)
  Pub->>Pub: invalide le fil et « Mes posts »
  Pub->>Pub: state = AsyncData
  Pub-->>Form: Right(content)
  Form-->>Button: Right(content)
  Button->>User: snackbar de succès, ouvre le détail du contenu
```

## Étape par étape

### 1. Le widget : `CreatePublishButton`

Fichier : [`create_publish_button.widget.dart`](../../lib/application/screens/create/create_publish_button/create_publish_button.widget.dart)

Le bouton ne watche aucun notifier. Il écoute le formulaire avec un `ReactiveValueListenableBuilder`, pour se griser
tant que le contenu n'est pas publiable. Au clic, il appelle le notifier du formulaire :

```dart
final result = await ref.read(createFormNotifierProvider.notifier).publish();
```

Le widget garde ce qui relève de l'écran : afficher la snackbar, naviguer. Il ne construit rien et ne décide rien.

### 2. Le notifier du formulaire : `CreateFormNotifier`

Fichier : [`create_form.notifier.dart`](../../lib/application/screens/create/create_form/create_form.notifier.dart)

Le formulaire est porté par un notifier, et pas par un widget, parce que plusieurs widgets le partagent : le sélecteur
de type, les champs de chaque type, le bouton. Chacun lit ses contrôles ici.

`publish()` fait trois choses :

1. vérifie `isPublishable` ; sinon, marque les champs comme touchés pour afficher les erreurs, et rend `null` ;
2. construit l'entité (`TextContent`) à partir des contrôles, avec un nouvel `id` (`UuidX.generate()`) ;
3. confie la publication à `CreatePublishingNotifier`.

Le poids (`sizeInBytes`) est mis à `0` : ce n'est pas au formulaire de le calculer, et le use case ne lui ferait de
toute façon pas confiance.

### 3. Le notifier de publication : `CreatePublishingNotifier`

Fichier : [`create_publishing.notifier.dart`](../../lib/application/screens/create/create_publishing/create_publishing.notifier.dart)

Pourquoi un second notifier ? Parce que l'état « publication en cours » et le formulaire n'intéressent pas les mêmes
widgets. `CreatePublishing` watche ce notifier et affiche un écran de chargement par-dessus le formulaire. Le formulaire
reste intact derrière, pour être retrouvé tel quel en cas d'échec.

Pour un lien, ce notifier appelle d'abord `FetchLinkPreviewUsecase` pour lire l'aperçu, ce qui peut prendre quelques
secondes : l'écran de chargement couvre tout ce temps.

Il appelle ensuite le use case, puis traduit le résultat :

```dart
return result.fold(
  onFailure: (SaveContentFailure failure) {
    final message = switch (failure) {
      SaveContentFailure.storageError => ref.l10n.homeGetContentsStorageError,
      SaveContentFailure.unknown => ref.l10n.createSaveError,
      SaveContentFailure.invalidContent => ref.l10n.createInvalidContentError,
    };
    return Left(message);
  },
  onSuccess: (Content savedContent) {
    ref.invalidate(homeFeedNotifierProvider);
    ref.invalidate(ownContentsSectionNotifierProvider);
    return Right(savedContent);
  },
);
```

Deux points à retenir :

- l'échec typé devient **un texte traduit** ici, dans l'application, jamais dans le use case ;
- en cas de succès, le notifier **invalide** le fil d'accueil et la liste « Mes posts », pour qu'ils se rechargent et
  affichent le nouveau contenu.

### 4. Le use case : `SaveContentUsecase`

Fichier : [`save_content.usecase.dart`](../../lib/logic/usecases/content/save_content/save_content.usecase.dart)

C'est ici que vivent les règles métier de l'enregistrement :

- un dessin hors limites n'est jamais enregistré (`Drawing.isValid`) → `SaveContentFailure.invalidContent` ;
- le poids est **recalculé** avec `Content.sizeInBytesOf`, car le budget des échanges et le nettoyage du stockage s'y
  fient ;
- les photos envoyées chez un hébergeur sont rattachées au contenu **avant** de l'enregistrer. Si l'enregistrement
  échoue, les photos rattachées à un contenu absent seront purgées comme orphelines. Dans l'ordre inverse, un
  rattachement raté laisserait un post publié dont les photos seraient supprimées.

Le use case ne lève jamais : `DatasourceException` devient `storageError`, l'imprévu devient `unknown` et part dans le
journal des erreurs (voir [02-couches-et-dependances.md](02-couches-et-dependances.md)). Le détail de ce use case est
dans [../usecases/](../usecases/).

### 5. Les repositories : `DriftUploadedImageRepository`, `DriftContentRepository`

Fichier : [`content.repository.drift.dart`](../../lib/infra/resources/content/content/content.repository.drift.dart)

```dart
Future<Content> addOne(Content entity) {
  return guardDrift(_source, () async {
    await _database
        .into(_database.contents)
        .insert(_insertCompanion(entity, DateTime.now()), onConflict: _upsert(entity));
    return entity;
  });
}
```

- `guardDrift` transforme toute erreur SQLite en `DatasourceException`.
- `ContentDriftMapper.toCompanion` convertit l'entité en ligne de la table `contents` : une seule table pour les quatre
  types de contenu, les colonnes d'un autre type restent nulles.
- `onConflict: DoUpdate(...)` est un upsert. On n'utilise jamais `REPLACE`, qui supprimerait la ligne d'abord, et avec
  elle, par cascade, les réactions du contenu.
- La date d'enregistrement sur ce téléphone (`stored_at`) est posée à l'insertion, mais pas écrasée par un upsert.

### 6. La base : `AppDatabase`

Fichier : [`drift.database.dart`](../../lib/infra/resources/drift.database.dart)

La table est déclarée en SQL dans
[`content.table.drift`](../../lib/infra/resources/content/content/content.table.drift). drift génère le code Dart
correspondant (`ContentsCompanion`, `ContentRow`). La base tourne dans un isolate d'arrière-plan : l'écriture ne bloque
pas l'interface.

### 7. Le retour

Le résultat remonte : `Content` → `Right(content)` → `Right(content)` → le bouton. Le bouton affiche une snackbar de
succès, puis remplace la page de création par le détail du contenu (`context.pushReplacement(contentDetailPath, ...)`).
Un retour ramène ainsi directement là où la création avait été lancée.

En cas d'échec, le bouton affiche le message d'erreur, et le formulaire est toujours là.

## Qui fait quoi, en résumé

| Couche | Classe | Sa responsabilité dans cette action |
| ----------- | ------------------------- | -------------------------------------------------------------------- |
| Widget | `CreatePublishButton` | Déclencher, afficher le résultat, naviguer |
| Widget | `CreatePublishing` | Afficher le chargement pendant la publication |
| Notifier | `CreateFormNotifier` | Valider le formulaire, construire l'entité |
| Notifier | `CreatePublishingNotifier` | Appeler le use case, traduire l'échec, rafraîchir les listes |
| Use case | `SaveContentUsecase` | Règles métier : validité, poids, rattachement des photos |
| Repository | `DriftContentRepository` | Écrire la ligne, en upsert, sous `guardDrift` |
| Base | `AppDatabase` | SQLite, dans un isolate |

## Second exemple : supprimer son post, via un service

Publier ne passe par aucun service : aucune autre opération n'a besoin de cette suite d'étapes. Supprimer son post, si.

```mermaid
sequenceDiagram
  participant Notif as DeleteContentButtonNotifier
  participant UC as DeleteOwnContentUsecase
  participant Svc as DeleteContentsService
  participant Repo as DriftContentRepository
  participant DB as AppDatabase

  Notif->>UC: call(DeleteOwnContentParams)
  UC->>Repo: getById(contentId)
  Repo-->>UC: Content ou null
  alt absent
    UC-->>Notif: Left(notFound)
  else reçu d'un pair
    UC-->>Notif: Left(notOwned)
  else créé ici
    UC->>Svc: call(DeleteContentsParams)
    Svc->>Repo: deleteManyAsSeen(ids, now)
    Repo->>DB: un batch : INSERT seen_contents + DELETE contents
    Note over DB: réactions, commentaires et traces<br/>partent par ON DELETE CASCADE
    Svc-->>UC: Right ou Left(DeleteContentsFailure)
    UC-->>Notif: Right ou Left(DeleteOwnContentFailure)
  end
  Notif->>Notif: message traduit, recharge les listes
```

Ce qu'il faut voir :

- **Le use case** porte la règle propre à cette action : on ne supprime que ce qu'on a soi-même publié.
- **Le service** porte la suppression commune à trois use cases : supprimer et marquer comme « déjà vu », pour qu'un
  pair ne puisse pas faire revenir le contenu.
- **Le repository** écrit les deux dans un seul batch, donc une seule transaction : tout passe ou rien ne passe.
- **Le use case traduit** l'échec du service (`DeleteContentsFailure`) dans son propre enum
  (`DeleteOwnContentFailure`). L'application ne voit jamais les échecs d'un service.

Après le succès, `DeleteContentButtonNotifier` lance aussi `PurgeOrphanHostedImagesUsecase` sans l'attendre : les photos
du post sont supprimées chez leur hébergeur. C'est l'application qui enchaîne les deux use cases, car un use case n'en
appelle jamais un autre.

## Pour aller plus loin

- Les écrans et leurs notifiers : [../vues/](../vues/).
- Les use cases un par un : [../usecases/](../usecases/).
- Les repositories et leurs requêtes : [../repositories/](../repositories/).
- Une action bien plus longue, l'échange avec un pair : [../exchange/](../exchange/).
