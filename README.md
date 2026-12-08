# 🏁 PitWall

Application compagnon **F1 + WEC** : calendrier unifié, résultats, classements, fiches pilotes et équipes
avec favoris, et **ligues de pronostics entre amis**.
Projet Android — front **Flutter**, back **Express / PostgreSQL**, API REST sécurisée par **JWT** et documentée avec **Swagger**.
L'application fonctionne **hors connexion** grâce à un cache local **Hive** synchronisé au **Splash Screen**.

**Données réelles, saison 2026** :
- F1 : API publique [Jolpica-F1](https://api.jolpi.ca) (successeur d'Ergast), couleurs d'écurie [OpenF1](https://openf1.org).
- WEC (pas d'API publique) : horaires officiels [fiawec.com](https://www.fiawec.com), engagés et résultats
  [Wikipedia](https://en.wikipedia.org/wiki/2026_FIA_World_Endurance_Championship), puis saisie via les routes admin.
- Photos des voitures : [Wikimedia Commons](https://commons.wikimedia.org) uniquement (licences libres,
  auteur et licence affichés sous chaque photo). Les photos officielles, protégées, ne sont pas utilisées.

Le serveur **se met à jour tout seul** : il réimporte les données peu après chaque course (dès que les
sources publient les résultats) et une fois par jour. L'app récupère les nouveautés à sa synchro suivante.

```
PitWall/
├── backend/            API REST Node.js (Express)
│   ├── db/             schema.sql, seed.sql (référentiel), data/wec-2026.json (données WEC)
│   ├── docs/           openapi.yaml (contrat Swagger)
│   ├── scripts/        init-db.js, import.js, fetch-wec.js
│   ├── src/            config · middlewares · controllers · services · routes · utils
│   └── test/           tests unitaires (node --test)
├── mobile/             application Flutter
└── docs/               notes pour le guide développeur (modèle de données, algorithmes)
```

Pour découvrir le code, commencer par [docs/lire-le-code.md](docs/lire-le-code.md) (ordre de lecture et vocabulaire).

## 1. Lancer le back

Prérequis : Node.js 20+ et PostgreSQL 14+.

```bash
# Créer la base (une seule fois), par exemple avec psql :
#   CREATE USER pitwall WITH PASSWORD 'pitwall';
#   CREATE DATABASE pitwall OWNER pitwall;

cd backend
cp .env.example .env        # puis remplir JWT_ACCESS_SECRET et ADMIN_PASSWORD
npm install
npm run db:setup            # ⚠️ réinitialise la base : schéma + admin + import F1 et WEC
npm run dev
```

- API : http://localhost:3000/api
- Swagger : http://localhost:3000/api-docs (bouton **Authorize** pour coller un access token)

### Mettre à jour les données

| Commande | Effet |
|---|---|
| `npm run import:f1` | Réimporte la saison F1 depuis Jolpica (à lancer après chaque Grand Prix) |
| `npm run fetch:wec` | Régénère `db/data/wec-2026.json` depuis fiawec.com et Wikipedia |
| `npm run import:wec` | Charge ce fichier en base |
| `npm run fetch:images` | Cherche les photos manquantes sur Commons (`-- --refresh` : toutes) → `public/cars/` + `db/data/cars-2026.json` |
| `npm test` | Tests unitaires (barème, départage, équipages) |

Les imports sont **idempotents** : relancés, ils ne modifient que ce qui a changé et conservent les
pronostics (qui sont recalculés). Équivalent depuis Swagger : `POST /admin/import/{series}` (compte admin).
L'actualisation automatique se désactive avec `AUTO_REFRESH=false` dans `.env`.

## 2. Lancer le mobile

Prérequis : Flutter 3.24+.

```bash
cd mobile
flutter pub get
flutter run                                    # émulateur Android : l'API est jointe via 10.0.2.2
flutter run -d windows --dart-define=API_URL=http://localhost:3000/api   # sans émulateur, sur Windows
flutter run --dart-define=API_URL=http://192.168.x.x:3000/api            # téléphone réel sur le même Wi-Fi
```

Sous **PowerShell**, lancer le back et le mobile dans deux terminaux séparés (pas de `&&` dans Windows PowerShell 5).
Dans VS Code, la configuration **« Backend + Mobile (Windows) »** lance les deux d'un coup (F5).

En développement l'API est en HTTP : `android:usesCleartextTraffic="true"` est activé dans
`android/app/src/main/AndroidManifest.xml` (à retirer en production, avec HTTPS).

## 3. Tester rapidement

1. Lancer l'app → le Splash synchronise la saison 2026 : 23 GP de F1, 8 manches WEC, 35 voitures WEC.
2. **Calendrier** → « À venir » (prochaine session et compte à rebours en tête) / « Terminées » (avec le vainqueur).
   Une épreuve passe dans « Terminées » à son arrivée ; pendant la course elle est marquée « En cours ».
3. **Classements WEC** → pilotes regroupés par équipage avec le numéro de voiture, comme sur fiawec.com
   (points par manche en colonnes sur grand écran, en dépliant la ligne sur téléphone).
4. **Équipes** (Classements et Paddock) → photo de chaque voiture, créditée.
5. Onglet **Paddock** → fiches pilotes et équipes ; l'étoile ajoute aux favoris (affichés en tête et dans les classements).
6. Sur une fenêtre large (tablette, Windows), calendrier et paddock passent en **maître/détail**.
7. Couper le back → relancer l'app : bandeau « Mode hors connexion », tout reste consultable (photos déjà vues comprises).
8. Onglet **Pronostics** → créer un compte, créer une ligue WEC, pronostiquer les **6 Heures de Monza** (podium Hypercar, pole, vainqueur LMGT3).
9. Hors ligne, un pronostic est mis en file d'attente et envoyé à la synchro suivante.
10. Avec le compte admin (Swagger), `PUT /sessions/{id}/results` sur la course → les scores de la ligue sont calculés.

## Pistes pour la suite

- Synchro automatique des données au lancement de l'appli.
- Trouver une alternative pour importer les données du WEC.
- Live timing pendant les sessions via OpenF1 (à n'activer qu'à la demande, pour la batterie).
