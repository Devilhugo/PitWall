const test = require('node:test');
const assert = require('node:assert/strict');
const { assignRanks, compareCountback } = require('../src/utils/ranking');

test('countback : plus de victoires devant', () => {
  assert.ok(compareCountback([1, 5], [2, 2]) < 0);
});

test('countback : victoires égales, on compare les 2es places', () => {
  assert.ok(compareCountback([1, 3, 3], [1, 2, 9]) > 0);
});

test('countback : résultats identiques = égalité parfaite', () => {
  assert.equal(compareCountback([4, 1], [1, 4]), 0);
});

test('assignRanks : rang partagé puis saut (1, 1, 3)', () => {
  const rows = assignRanks([{ points: 10 }, { points: 10 }, { points: 4 }], ['points']);
  assert.deepEqual(rows.map((r) => r.rank), [1, 1, 3]);
});
