import assert from 'node:assert/strict';
import test from 'node:test';
import { AsciiGrid } from './ascii-grid.ts';

test('surface starts blank and clips multiline writes at its boundaries', () => {
  const grid = new AsciiGrid(3, 2);
  const read = () => {
    const result: [string, number, number][] = [];
    grid.forEachCell((char, x, y) => result.push([char, x, y]));
    return result;
  };
  assert.deepEqual(read(), []);
  grid.write(-1, -1, 'skip\nABCDX\nEFGHX\noutside');
  assert.deepEqual(read(), [
    ['B', 0, 0], ['C', 1, 0], ['D', 2, 0],
    ['F', 0, 1], ['G', 1, 1], ['H', 2, 1],
  ]);
  grid.clear();
  assert.deepEqual(read(), []);
  grid.write(2, 1, '█extra');
  assert.deepEqual(read(), [['█', 2, 1]]);
});
