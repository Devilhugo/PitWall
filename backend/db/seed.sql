-- =====================================================================
-- PitWall — données de référence
-- Les championnats et catégories sont fixes. Tout le reste (saisons, équipes, pilotes,
-- engagements, courses, résultats) est chargé par les imports :
--   npm run import:f1    → API publique Jolpica-F1 (+ couleurs d'équipe OpenF1)
--   npm run import:wec   → db/data/wec-<année>.json (fiawec.com + Wikipedia, pas d'API publique)
-- =====================================================================

INSERT INTO series (code, name) VALUES
  ('f1', 'Formule 1'),
  ('wec', 'Championnat du monde d''endurance FIA');

INSERT INTO categories (series_id, code, name)
SELECT id, c.code, c.name FROM series, (VALUES ('HYPERCAR', 'Hypercar'), ('LMGT3', 'LMGT3')) AS c(code, name)
 WHERE series.code = 'wec';
