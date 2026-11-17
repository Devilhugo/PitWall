const test = require('node:test');
const assert = require('node:assert/strict');
const { computeScore, raceOutcome } = require('../src/services/scoring.service');

const noBonus = { pole: null, classWinner: null };

test('podium exact + pole : score maximum F1 (35)', () => {
  const score = computeScore({ p1: 1, p2: 2, p3: 3, pole: 1, classWinner: null }, { podium: [1, 2, 3], pole: 1, classWinner: null });
  assert.equal(score, 35);
});

test('pilotes sur le podium mais mal placés : 3 pts chacun', () => {
  assert.equal(computeScore({ p1: 3, p2: 1, p3: 2, ...noBonus }, { podium: [1, 2, 3], ...noBonus }), 9);
});

test('pilote hors podium : 0 pt', () => {
  assert.equal(computeScore({ p1: 1, p2: 9, p3: 8, ...noBonus }, { podium: [1, 2, 3], ...noBonus }), 10);
});

test('WEC : bonus catégorie gagnante (LMGT3)', () => {
  const outcome = { podium: [1, 2, 3], pole: 2, classWinner: 50 };
  assert.equal(computeScore({ p1: 1, p2: 2, p3: 3, pole: 2, classWinner: 50 }, outcome), 40);
  assert.equal(computeScore({ p1: 1, p2: 2, p3: 3, pole: 2, classWinner: 51 }, outcome), 35);
});

test('raceOutcome WEC : podium et pole en Hypercar, vainqueur en LMGT3', () => {
  const rows = [
    { type: 'RACE', entry_id: 10, rank: 1, category: 'HYPERCAR' },
    { type: 'RACE', entry_id: 11, rank: 2, category: 'HYPERCAR' },
    { type: 'RACE', entry_id: 12, rank: 3, category: 'HYPERCAR' },
    { type: 'RACE', entry_id: 50, rank: 1, category: 'LMGT3' },
    { type: 'QUALIFYING', entry_id: 12, rank: 1, category: 'HYPERCAR' },
    { type: 'HYPERPOLE', entry_id: 11, rank: 1, category: 'HYPERCAR' },
    { type: 'HYPERPOLE', entry_id: 51, rank: 1, category: 'LMGT3' },
  ];
  // L'Hyperpole prime sur les qualifications ; la pole LMGT3 est ignorée.
  assert.deepEqual(raceOutcome(rows, 'wec'), { podium: [10, 11, 12], pole: 11, classWinner: 50 });
});

test('raceOutcome F1 : pas de catégorie, ni de bonus de catégorie', () => {
  const rows = [
    { type: 'RACE', entry_id: 3, rank: 3, category: null },
    { type: 'RACE', entry_id: 1, rank: 1, category: null },
    { type: 'RACE', entry_id: 2, rank: 2, category: null },
    { type: 'QUALIFYING', entry_id: 2, rank: 1, category: null },
  ];
  assert.deepEqual(raceOutcome(rows, 'f1'), { podium: [1, 2, 3], pole: 2, classWinner: null });
});
