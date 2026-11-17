-- =====================================================================
-- PitWall — schéma PostgreSQL
-- ⚠️ Ce script RÉINITIALISE la base (DROP puis CREATE) : réservé au développement.
-- =====================================================================

DROP TABLE IF EXISTS import_runs, sync_epoch, deletions, predictions, league_members, leagues, results, sessions, races,
  entry_drivers, entries, drivers, teams, categories, seasons, series, refresh_tokens, users CASCADE;

-- ---------- Utilisateurs & authentification ----------
CREATE TABLE users (
  id            SERIAL PRIMARY KEY,
  email         VARCHAR(255) NOT NULL,
  username      VARCHAR(50)  NOT NULL,
  password_hash TEXT         NOT NULL,
  role          VARCHAR(10)  NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin')),
  created_at    TIMESTAMPTZ  NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX users_email_uq ON users (lower(email));

-- Les refresh tokens ne sont jamais stockés en clair : uniquement leur empreinte SHA-256.
CREATE TABLE refresh_tokens (
  id         SERIAL PRIMARY KEY,
  user_id    INT         NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash CHAR(64)    NOT NULL UNIQUE,
  expires_at TIMESTAMPTZ NOT NULL,
  revoked_at TIMESTAMPTZ
);

-- ---------- Référentiel sportif ----------
CREATE TABLE series (
  id   SERIAL PRIMARY KEY,
  code VARCHAR(10)  NOT NULL UNIQUE CHECK (code IN ('f1', 'wec')),
  name VARCHAR(100) NOT NULL
);

CREATE TABLE seasons (
  id        SERIAL PRIMARY KEY,
  series_id INT NOT NULL REFERENCES series(id),
  year      INT NOT NULL,
  UNIQUE (series_id, year)
);

-- Catégories WEC (Hypercar, LMGT3). Inutilisées en F1 (category_id NULL).
CREATE TABLE categories (
  id         SERIAL PRIMARY KEY,
  series_id  INT         NOT NULL REFERENCES series(id),
  code       VARCHAR(20) NOT NULL,
  name       VARCHAR(50) NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (series_id, code)
);

CREATE TABLE teams (
  id         SERIAL PRIMARY KEY,
  series_id  INT          NOT NULL REFERENCES series(id),
  ref        VARCHAR(60),             -- identifiant dans la source importée (ex. 'mclaren' chez Jolpica)
  name       VARCHAR(100) NOT NULL,
  color      CHAR(7)      NOT NULL DEFAULT '#888888', -- couleur d'équipe (pas de logo : ils sont protégés)
  nationality VARCHAR(60),
  updated_at TIMESTAMPTZ  NOT NULL DEFAULT now(),
  UNIQUE (series_id, ref)
);

CREATE TABLE drivers (
  id          SERIAL PRIMARY KEY,
  ref         VARCHAR(80) UNIQUE,     -- identifiant dans la source importée, préfixé par le championnat
  first_name  VARCHAR(50) NOT NULL,
  last_name   VARCHAR(50) NOT NULL,
  code        VARCHAR(3),
  nationality VARCHAR(60),
  birth_date  DATE,
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Un "engagement" = une voiture engagée sur une saison.
-- F1 : 1 pilote par engagement. WEC : un équipage de 2-3 pilotes.
-- Ce modèle unique permet de traiter les deux championnats avec le même code.
CREATE TABLE entries (
  id          SERIAL PRIMARY KEY,
  season_id   INT        NOT NULL REFERENCES seasons(id),
  team_id     INT        NOT NULL REFERENCES teams(id),
  category_id INT        REFERENCES categories(id),
  car_number  VARCHAR(4) NOT NULL,
  car_model   VARCHAR(80),            -- ex. 'Toyota TR010 Hybrid' (WEC), 'Alpine A526' (F1)
  -- Photo de la voiture : fichier sous licence libre (Wikimedia Commons) servi par l'API sous /media.
  -- Les photos officielles sont protégées : on n'utilise que des images libres, créditées.
  image_path   VARCHAR(200),          -- ex. 'cars/wec-8-1a2b3c4d.jpg'
  image_credit VARCHAR(300),          -- ex. 'Photo : Jane Doe, CC BY-SA 4.0'
  image_source VARCHAR(400),          -- page Commons du fichier (auteur, licence complète)
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (season_id, car_number)
);

CREATE TABLE entry_drivers (
  entry_id  INT NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
  driver_id INT NOT NULL REFERENCES drivers(id) ON DELETE CASCADE,
  -- Manches courues par ce pilote dans cette voiture (NULL = toute la saison).
  -- Indispensable en WEC : un 3e pilote peut ne disputer que les 24 Heures du Mans.
  rounds    INT[],
  PRIMARY KEY (entry_id, driver_id)
);

CREATE TABLE races (
  id         SERIAL PRIMARY KEY,
  season_id  INT          NOT NULL REFERENCES seasons(id),
  round      INT          NOT NULL,
  name       VARCHAR(100) NOT NULL,
  circuit    VARCHAR(100),
  country    VARCHAR(60),
  start_at   TIMESTAMPTZ  NOT NULL, -- départ de la course (UTC)
  updated_at TIMESTAMPTZ  NOT NULL DEFAULT now(),
  UNIQUE (season_id, round)
);

CREATE TABLE sessions (
  id         SERIAL PRIMARY KEY,
  race_id    INT         NOT NULL REFERENCES races(id) ON DELETE CASCADE,
  ref        VARCHAR(10),            -- clé stable pour les imports (FP1, Q, R…), NULL si saisie manuelle
  type       VARCHAR(20) NOT NULL
             CHECK (type IN ('PRACTICE', 'SPRINT_QUALIFYING', 'SPRINT', 'QUALIFYING', 'HYPERPOLE', 'RACE')),
  start_at   TIMESTAMPTZ NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (race_id, ref)
);

CREATE TABLE results (
  id             SERIAL PRIMARY KEY,
  session_id     INT          NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  entry_id       INT          NOT NULL REFERENCES entries(id),
  -- Écurie au moment du résultat (F1 : un pilote peut changer d'écurie en cours de saison).
  -- NULL = l'écurie de l'engagement.
  team_id        INT          REFERENCES teams(id),
  position       INT,                    -- classement général (NULL si non classé)
  class_position INT,                    -- classement dans la catégorie (WEC)
  points         NUMERIC(5,1) NOT NULL DEFAULT 0,
  status         VARCHAR(30)  NOT NULL DEFAULT 'FINISHED',
  updated_at     TIMESTAMPTZ  NOT NULL DEFAULT now(),
  UNIQUE (session_id, entry_id)
);

-- ---------- Ligues de pronostics ----------
CREATE TABLE leagues (
  id         SERIAL PRIMARY KEY,
  name       VARCHAR(60) NOT NULL,
  code       CHAR(6)     NOT NULL UNIQUE, -- code d'invitation partagé entre amis
  series_id  INT         NOT NULL REFERENCES series(id),
  owner_id   INT         NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE league_members (
  league_id INT         NOT NULL REFERENCES leagues(id) ON DELETE CASCADE,
  user_id   INT         NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (league_id, user_id)
);

CREATE TABLE predictions (
  id            SERIAL PRIMARY KEY,
  user_id       INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  league_id     INT NOT NULL REFERENCES leagues(id) ON DELETE CASCADE,
  race_id       INT NOT NULL REFERENCES races(id) ON DELETE CASCADE,
  p1_entry_id   INT NOT NULL REFERENCES entries(id),
  p2_entry_id   INT NOT NULL REFERENCES entries(id),
  p3_entry_id   INT NOT NULL REFERENCES entries(id),
  pole_entry_id INT REFERENCES entries(id),
  -- WEC uniquement : vainqueur pronostiqué de la catégorie LMGT3 ("catégorie gagnante").
  class_winner_entry_id INT REFERENCES entries(id),
  score        INT, -- NULL tant que la course n'a pas de résultats
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, league_id, race_id),
  CHECK (p1_entry_id <> p2_entry_id AND p1_entry_id <> p3_entry_id AND p2_entry_id <> p3_entry_id)
);

-- ---------- Synchronisation incrémentale ----------
-- "Pierres tombales" : trace des suppressions pour que le cache mobile puisse les répercuter.
CREATE TABLE deletions (
  id         BIGSERIAL PRIMARY KEY,
  table_name TEXT        NOT NULL,
  record_id  INT         NOT NULL,
  deleted_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX deletions_deleted_at_idx ON deletions (deleted_at);

-- Date de (ré)initialisation de la base. Un mobile synchronisé AVANT cette date a un cache
-- obsolète (identifiants réattribués, suppressions non tracées) : il doit tout recharger.
CREATE TABLE sync_epoch (created_at TIMESTAMPTZ NOT NULL DEFAULT now());

-- Journal des imports de données réelles (manuel, admin ou automatique).
CREATE TABLE import_runs (
  id          SERIAL PRIMARY KEY,
  series      VARCHAR(10) NOT NULL,
  year        INT         NOT NULL,
  trigger     VARCHAR(10) NOT NULL,        -- manual | admin | auto
  duration_ms INT         NOT NULL,
  summary     JSONB,                       -- résumé si succès
  error       TEXT,                        -- message si échec
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO sync_epoch DEFAULT VALUES;

CREATE OR REPLACE FUNCTION touch_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION log_deletion() RETURNS trigger AS $$
BEGIN
  INSERT INTO deletions (table_name, record_id) VALUES (TG_TABLE_NAME, OLD.id);
  RETURN OLD;
END $$ LANGUAGE plpgsql;

-- Modifier l'équipage d'une voiture doit aussi "rafraîchir" l'engagement pour la synchro.
CREATE OR REPLACE FUNCTION touch_entry() RETURNS trigger AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    UPDATE entries SET updated_at = now() WHERE id = OLD.entry_id;
  ELSE
    UPDATE entries SET updated_at = now() WHERE id = NEW.entry_id;
  END IF;
  RETURN NULL;
END $$ LANGUAGE plpgsql;

CREATE TRIGGER entry_drivers_touch AFTER INSERT OR UPDATE OR DELETE ON entry_drivers
  FOR EACH ROW EXECUTE FUNCTION touch_entry();

-- Mêmes triggers sur toutes les tables synchronisées vers le mobile (code factorisé).
DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['categories', 'teams', 'drivers', 'entries', 'races', 'sessions', 'results'] LOOP
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION touch_updated_at()', t || '_touch', t);
    EXECUTE format('CREATE TRIGGER %I AFTER DELETE ON %I FOR EACH ROW EXECUTE FUNCTION log_deletion()', t || '_tombstone', t);
    EXECUTE format('CREATE INDEX %I ON %I (updated_at)', t || '_updated_at_idx', t);
  END LOOP;
END $$;
