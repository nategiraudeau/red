import assert from 'node:assert/strict';
import test from 'node:test';
import { paintCell } from './terminal.ts';

test('full blocks tile without gaps at integer and fractional display scales', () => {
  for (const scale of [1, 1.25, 1.5, 2, 3]) {
    const rects: number[][] = [];
    const context = { fillRect: (...rect: number[]) => rects.push(rect) };
    for (let row = 0; row < 2; row++) {
      for (let col = 0; col < 3; col++) {
        paintCell(context as unknown as CanvasRenderingContext2D, '█', col, row, scale);
      }
    }
    assert.equal(rects.length, 6);
    for (const [x, y, w, h] of rects) {
      assert.ok([x, y, w, h].every(Number.isInteger));
      assert.ok(w > 0 && h > 0);
    }
    assert.equal(rects[0][0] + rects[0][2], rects[1][0]);
    assert.equal(rects[1][0] + rects[1][2], rects[2][0]);
    assert.equal(rects[0][1] + rects[0][3], rects[3][1]);
  }
});
