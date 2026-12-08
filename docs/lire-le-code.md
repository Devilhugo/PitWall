# Lire le code de PitWall

Ce guide indique par où commencer et dans quel ordre lire les fichiers.
Chaque fichier commence par un commentaire qui explique son rôle. Pour l'architecture détaillée,
le modèle de données et les algorithmes, voir [guide-developpeur-notes.md](guide-developpeur-notes.md).

## Vocabulaire

| Mot | Sens dans le projet |
|---|---|
| **série** (`series`) | Un championnat : `f1` ou `wec` |
| **course** (`race`) | Un week-end de course, par exemple « 6 Hours of Imola » |
| **session** | Une partie du week-end : essais, qualifications, Hyperpole, sprint, course |
| **engagement** (`entry`) | Une voiture inscrite à une saison : son numéro, son équipe et son équipage |
| **équipage** (`crew`) | Les pilotes d'une voiture. En WEC, ils sont plusieurs, et certains ne disputent que quelques manches (`rounds`) |
| **catégorie** | WEC uniquement : `HYPERCAR` (catégorie principale) ou `LMGT3` |
| **upsert** | « Insérer ou mettre à jour » : relancer un import ne crée pas de doublon |
| **synchro** | L'app télécharge seulement ce qui a changé et le range dans sa base locale (Hive) |

## Le back (Node.js / Express), dans l'ordre de lecture

1. [backend/src/server.js](../backend/src/server.js) démarre le serveur.
2. [backend/src/app.js](../backend/src/app.js) définit le trajet d'une requête : sécurité, JSON, route, erreurs.
3. [backend/src/routes/index.js](../backend/src/routes/index.js) liste toutes les adresses de l'API.
4. `backend/src/controllers/` contient un fichier par sujet. Un contrôleur lit la requête, vérifie, interroge la base et répond.
5. `backend/src/services/` contient le travail de fond : calcul des scores (`scoring`), classements (`standings`), synchro (`sync`), jetons (`token`), imports (`f1-import`, `wec-*`, `car-media`).
6. `backend/src/utils/` regroupe les petits outils partagés.

**Exemple : suivre `POST /api/predictions`.**
`routes/index.js` vérifie que l'utilisateur est connecté (`requireAuth`) et que les champs sont présents (`requireBody`).
Ensuite, `predictions.controller.js` → `upsert()` vérifie la ligue, la date limite et les voitures, puis enregistre.
Quand les résultats arrivent, `scoring.service.js` → `recomputeRaceScores()` calcule les points.

## Le mobile (Flutter), dans l'ordre de lecture

1. [mobile/lib/main.dart](../mobile/lib/main.dart) ouvre la base locale et lance l'app. Il contient aussi un rappel sur les widgets et Riverpod.
2. [mobile/lib/core/providers.dart](../mobile/lib/core/providers.dart) crée et partage tous les services.
3. [mobile/lib/features/splash/splash_page.dart](../mobile/lib/features/splash/splash_page.dart) synchronise les données au démarrage via `core/sync/sync_service.dart`.
4. [mobile/lib/features/home/home_shell.dart](../mobile/lib/features/home/home_shell.dart) affiche les 4 onglets.
5. Chaque dossier de `features/` correspond à un onglet ou un sujet :
   - un fichier `*_repository.dart` va chercher les données (cache local ou API) ;
   - un fichier `*_models.dart` décrit les données ;
   - un fichier `*_page.dart` affiche l'écran.

**Exemple : suivre l'affichage du calendrier.**
`races_page.dart` lit `calendarProvider`, qui appelle `RacesRepository.getCalendar()`.
Cette méthode lit les tables `races` et `sessions` dans Hive (`LocalCache.getAll`) et renvoie des `RaceView` prêtes à afficher.
Après chaque synchro, `lastSyncProvider` change, ce qui redessine l'écran.

## Vérifier qu'on n'a rien cassé

```bash
cd backend && npm test        # barème, départage, équipages
cd mobile  && flutter analyze && flutter test
```
