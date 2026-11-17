const test = require('node:test');
const assert = require('node:assert/strict');
const { groupCrews } = require('../src/services/standings.service');

const row = (id, name, car, points, roundPoints) => ({
  id, name, car_number: car, points, countback: '1,1', round_points: roundPoints,
});

test('WEC : les pilotes d\'une voiture au même bilan forment un seul équipage', () => {
  const crews = groupCrews([
    row(1, 'Sébastien Buemi', '8', 114, { 1: 25 }),
    row(2, 'Brendon Hartley', '8', 114, { 1: 25 }),
    row(3, 'Kamui Kobayashi', '7', 97, { 1: 15 }),
  ]);
  assert.equal(crews.length, 2);
  assert.equal(crews[0].name, 'Sébastien Buemi, Brendon Hartley');
  assert.deepEqual(crews[0].drivers.map((d) => d.id), [1, 2]);
});

test('un pilote qui a manqué une manche reste sur sa propre ligne (même numéro)', () => {
  const crews = groupCrews([
    row(1, 'Kevin Magnussen', '15', 75, { 1: 6, 2: 18 }),
    row(2, 'Dries Vanthoor', '15', 69, { 2: 18 }),
  ]);
  assert.equal(crews.length, 2);
});
