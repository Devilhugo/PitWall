# Notes pour le guide développeur

Base de travail pour les sections « architecture », « modèle de données » et « algorithmes » du rapport.

## Architecture

```mermaid
flowchart LR
  subgraph Sources[Sources publiques]
    J[Jolpica-F1 : calendrier, résultats]
    O[OpenF1 : couleurs d'écurie]
    W[fiawec.com : horaires WEC]
    K[Wikipedia : engagés et résultats WEC]
  end
  J --> IMP
  O --> IMP
  W --> FW[fetch-wec.js] --> JSON[(db/data/wec-2026.json)] --> IMP
  K --> FW
  subgraph Back[API REST Express]
    IMP[Services d'import] --> DB
    E[Routes] --> M[Middlewares : auth JWT, validation, erreurs]
    M --> C[Controllers]
    C --> SV[Services : tokens, scoring, classements, synchro, catalogue]
    SV --> DB[(PostgreSQL)]
  end
  subgraph Mobile[Application Flutter]
    UI[Écrans / widgets] --> P[Providers Riverpod]
    P --> R[Repositories]
    R --> H[(Hive - cache local)]
    R --> API[ApiClient Dio + intercepteur JWT]
    S[SyncService - Splash] --> H
    S --> API
    S --> N[Rappels locaux]
  end
  API -- HTTP(S) / JSON --> E
```

**Le back est un agrégateur** : il importe les données des sources publiques dans sa propre base, et
l'application ne parle qu'à notre API. Avantages : un seul format de données, le mode hors ligne repose
sur une seule synchro, et une panne de Jolpica n'empêche pas l'app de fonctionner.

- **F1** : `f1-import.service.js` interroge Jolpica-F1 (successeur d'Ergast : pagination de 100 lignes,
  ~4 requêtes/s) et OpenF1 pour les couleurs. Lancement par `npm run import:f1` ou `POST /admin/import/f1`
  après chaque Grand Prix.
- **WEC** : aucune API publique. `scripts/fetch-wec.js` lit les **horaires officiels** dans les données
  structurées JSON-LD (`schema.org/SportsEvent`) des pages de fiawec.com, et les **engagés / équipages /
  résultats** dans les tableaux Wikipedia (qui citent les documents FIA WEC). Le résultat est un fichier
  JSON versionné ; `wec-import.service.js` le charge en base. Les manches suivantes se complètent avec les
  routes admin (`PUT /sessions/{id}/results`, `PUT /entries/{id}/drivers`…) : la contrainte devient une
  démonstration des routes POST / PUT / DELETE.

**Back** : architecture en couches. Les routes déclarent l'URL et les middlewares, les contrôleurs traitent la
requête, les services contiennent la logique réutilisable (`catalog.service.js` est partagé par les deux
imports et par les routes admin). Les erreurs sont centralisées (`errorHandler`) avec un format unique.

**Mobile** : organisation par fonctionnalité (`features/races`, `features/paddock`, `features/leagues`…) et un
dossier `core` pour le transverse (réseau, cache, synchro, notifications, thème). Pattern **Repository** :
les écrans ne savent pas si la donnée vient du réseau ou du cache.

## Modèle de données

```mermaid
erDiagram
  SERIES ||--o{ SEASONS : contient
  SERIES ||--o{ TEAMS : regroupe
  SERIES ||--o{ CATEGORIES : "définit (WEC)"
  SEASONS ||--o{ RACES : planifie
  SEASONS ||--o{ ENTRIES : engage
  TEAMS ||--o{ ENTRIES : aligne
  CATEGORIES |o--o{ ENTRIES : classe
  ENTRIES ||--o{ ENTRY_DRIVERS : "équipage"
  DRIVERS ||--o{ ENTRY_DRIVERS : pilote
  RACES ||--o{ SESSIONS : comporte
  SESSIONS ||--o{ RESULTS : produit
  ENTRIES ||--o{ RESULTS : obtient
  TEAMS |o--o{ RESULTS : "écurie du moment"
  USERS ||--o{ LEAGUES : possède
  LEAGUES ||--o{ LEAGUE_MEMBERS : compte
  USERS ||--o{ LEAGUE_MEMBERS : rejoint
  USERS ||--o{ PREDICTIONS : fait
  LEAGUES ||--o{ PREDICTIONS : regroupe
  RACES ||--o{ PREDICTIONS : concerne
  USERS ||--o{ REFRESH_TOKENS : détient
```

Choix clés :

- **Engagement** (`entries`) = une voiture sur une saison. En F1 elle a un pilote, en WEC un équipage de
  2-3 pilotes. Résultats et pronostics pointent vers l'engagement : le même code gère les deux championnats.
- **Équipage variable** : `entry_drivers.rounds` liste les manches disputées par un pilote dans la voiture
  (`NULL` = toute la saison). Exemple réel 2026 : Ross Gunn ne dispute que les 24 Heures du Mans dans
  l'Aston Martin #007. Sans cette colonne, il hériterait des points de toute la saison.
- **Écurie du moment** : `results.team_id` garde l'écurie au moment du résultat (un pilote F1 peut être
  transféré en cours de saison : ses points restent à son ancienne écurie).
- **Catégories** WEC (Hypercar, LMGT3) : `results.class_position` = place dans la catégorie.
- **Clés stables** (`ref` sur équipes, pilotes et sessions) : un import relancé met à jour les mêmes lignes,
  les identifiants ne changent pas et les pronostics restent valides.

## Algorithmes

1. **Synchronisation incrémentale** (`sync.service.js` / `sync_service.dart`) : le serveur relève son
   heure, renvoie les lignes modifiées depuis `since` et les suppressions (table `deletions`, alimentée par
   trigger). Le mobile fait un upsert idempotent puis enregistre `serverTime`. Une ligne reçue deux fois
   est sans effet ; aucune n'est perdue. Si la base a été réinitialisée après la dernière synchro
   (`since` < `sync_epoch`), le serveur renvoie tout avec `reset: true` et le mobile vide d'abord son cache.
2. **Import idempotent** (`utils/sql.js` → `upsert`) : `INSERT … ON CONFLICT DO UPDATE … WHERE (colonnes)
   IS DISTINCT FROM (nouvelles valeurs)`. Une ligne inchangée n'est **pas** réécrite, donc son `updated_at`
   ne bouge pas et la synchro suivante ne renvoie rien. Vérifié : un second import complet ne modifie aucune ligne.
3. **Reconstitution des résultats WEC** (`wec-source.service.js`) : analyse des tableaux wiki avec dépliage des
   `rowspan`/`colspan`, position de chaque voiture à chaque manche (par voiture en LMGT3, via un pilote
   présent à la manche en Hypercar), pole = cellule en gras, points recalculés avec le barème officiel
   (6 h : 25-18-15…, 24 h : 50-36-30…, +1 pour la pole en Hyperpole). Contrôle automatique : les points
   recalculés sont comparés au total publié de chaque pilote et de chaque voiture. Résultat 2026 :
   identiques pour toutes les voitures LMGT3 et tous les pilotes, sauf 4 pilotes (1 à 2 points d'écart,
   voitures #009 et #23) : incohérences de la source elle-même, puisque le classement par voiture de la #23
   confirme notre total.
4. **File d'attente hors ligne** (`predictions_repository.dart`) : clé (ligue, course) → la dernière saisie
   remplace la précédente. Rejouée à la synchro ; arrêt au premier échec réseau ; un refus métier
   (deadline) retire l'élément. L'API fait un upsert, donc un renvoi est sans risque.
5. **Calcul des scores** (`scoring.service.js`) : fonctions pures `raceOutcome` (podium, pole, vainqueur de
   catégorie) et `computeScore`. Barème : 10 pts place exacte, 3 pts sur le podium mal placé, 5 pts pole,
   et en WEC 5 pts pour le vainqueur LMGT3 (« catégorie gagnante »). En WEC, podium et pole se jugent en
   Hypercar, sur la place dans la catégorie. Mise à jour de tous les pronostics en une requête (`unnest`).
6. **Classements** (`standings.service.js`, `ranking.js`) : agrégation SQL, regroupement par catégorie,
   rang « compétition » (1, 1, 3) et **départage FIA (countback)** : à points égaux, plus de victoires,
   puis de 2es places, etc. Vérifié : rangs et points identiques au classement officiel F1 2026
   (24 pilotes, 11 écuries).
7. **Authentification JWT** (`token.service.js`, `api_client.dart`) : access token 15 min + refresh token
   à usage unique, haché en base. Rotation à chaque refresh, révocation de toutes les sessions si un
   refresh token déjà utilisé est présenté (vol probable). Côté mobile, l'intercepteur renouvelle le
   token et rejoue la requête de façon transparente ; les jetons sont dans le stockage sécurisé.
8. **Jointures côté mobile** (`races_repository.dart`, `paddock_repository.dart`) : index `Map<id, ligne>` →
   O(n + m). Les fiches pilotes/équipes sont calculées en un passage sur les résultats, avec les mêmes
   règles que le serveur (manches de l'équipage, écurie du moment).
9. **Actualisation automatique** (`auto-refresh.service.js`) : toutes les 30 min, le serveur réimporte une
   saison si une course est terminée (départ + durée estimée : 3 h en F1, 7 h ou 25 h en WEC) depuis moins de
   3 jours sans résultats (nouvel essai au plus toutes les 2 h, le temps que les sources publient), ou si le
   dernier import réussi a plus de 24 h. Le journal `import_runs` survit aux redémarrages : pas de rafale d'imports.
10. **Photos des voitures** (`car-media.service.js`) : recherche Wikimedia Commons du plus précis au plus
    général — numéro de la voiture (« …TR010 Hybrid No.8… », ou équipe + numéro), pilote en F1, modèle de la
    saison, modèle toutes années avec un contexte course, puis image de l'article. Seuls les fichiers hébergés
    sur Commons (donc libres) sont acceptés ; auteur et licence sont stockés et affichés. Nom de fichier =
    hash du fichier source : un cache n'affiche jamais une photo périmée. Résultat 2026 : 59 voitures sur 59.
11. **Classement par équipage** (`standings.service.js` → `groupCrews`) : en WEC, les pilotes d'une même voiture
    au bilan identique (points, départage, points par manche) forment une seule ligne, comme sur fiawec.com.
12. **Calendrier calé sur l'heure réelle** (`races_page.dart`) : une épreuve est « en cours » entre son départ et
    son arrivée estimée, puis « terminée ». Pas de minuterie permanente : un seul réveil est programmé au
    prochain changement visible (début de session, fin de course, minute suivante du compte à rebours le
    dernier jour), plus un recalcul quand l'app revient au premier plan.

## Économie d'énergie et portabilité

- Aucun polling : réseau uniquement au Splash et au « tirer pour actualiser ».
- Rappels de session (15 min avant qualifications et courses, fenêtre de 7 jours) programmés auprès du
  système après chaque synchro, en mode « inexact » : aucune tâche de fond, Android regroupe les réveils.
- Timeout court (5 s) : bascule rapide en hors ligne sur réseau faible.
- Comptes à rebours calculés à l'affichage, pas de `Timer` permanent.
- Thème sombre automatique (économie sur écran OLED).
- Layout adaptatif : barre en bas sur téléphone, rail latéral à partir de 840 dp ; **vue maître/détail**
  (liste + fiche côte à côte) pour le calendrier et le paddock dès 720-760 dp de largeur utile.

## Droits d'auteur

Aucun logo ni photo officielle : couleurs d'équipe (OpenF1 pour la F1, couleur générique par constructeur
en WEC) et icônes Material. Les photos de voitures viennent exclusivement de Wikimedia Commons (licences
CC BY / CC BY-SA / domaine public) ; chaque photo affiche son auteur et sa licence, comme l'exigent ces licences.
Côté mobile, elles sont mises en cache sur le téléphone au premier affichage (`media_cache.dart`). Les noms de courses, pilotes et résultats sont des faits publics ;
les sources sont citées dans `db/data/wec-2026.json` et dans la description Swagger.

## Tests

- Back : `npm test` (node:test) → barème, extraction podium/pole/catégorie, countback, rangs.
- Mobile : `flutter test` → rangs WEC/F1, deadline des pronostics, sélection des rappels.
