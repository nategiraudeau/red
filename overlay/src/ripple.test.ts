import { CRESCENT_GLYPHS, TRAIL_GLYPHS } from './glyphs.ts';
import assert from 'node:assert/strict';
import test from 'node:test';
import { AsciiGrid } from './ascii-grid.ts';
import { composeRipple, rippleFrame, rippleGeometry, rippleApproachingLeft, RIPPLE_DURATION_MS, RIPPLE_FRAMES } from './ripple.ts';

function cellsAt(progress: number) {
  const grid = new AsciiGrid(100, 40);
  composeRipple(grid, progress);
  const cells: [string, number, number][] = [];
  grid.forEachCell((char, col, row) => cells.push([char, col, row]));
  return cells;
}

test('large crescent sweeps right to left and remains vertically centered', () => {
  assert.deepEqual(cellsAt(0), []);
  assert.deepEqual(cellsAt(1), []);
  const early = cellsAt(.1);
  const late = cellsAt(.6);
  assert.ok(early.length > 0 && late.length > 0);
  const meanColumn = (cells: typeof early) => cells.reduce((sum, [, col]) => sum + col, 0) / cells.length;
  assert.ok(meanColumn(early) > meanColumn(late));
  const lookup = new Map(late.map(([char, col, row]) => [`${col},${row}`, char]));
  for (const [char, col, row] of late) assert.equal(lookup.get(`${col},${39 - row}`), char);
  assert.ok(late.length < 4000 / 2);
  assert.equal(CRESCENT_GLYPHS.length, 12);
  assert.equal(TRAIL_GLYPHS.length, 24);
  assert.equal(new Set(TRAIL_GLYPHS).size, 24);
  assert.equal(new Set(CRESCENT_GLYPHS).size, 12);
  assert.deepEqual(new Set(late.map(([char]) => char)), new Set(CRESCENT_GLYPHS));
});

test('fixed 60 FPS clock has 60 intervals, custom horizontal-travel easing, and no accumulated drift', () => {
  assert.equal(RIPPLE_DURATION_MS, 1000);
  assert.equal(RIPPLE_FRAMES, 60);
  assert.deepEqual(rippleFrame(-10), rippleFrame(0));
  assert.deepEqual(rippleFrame(1), rippleFrame(15));
  assert.equal(rippleFrame(17).frame, 1);
  assert.equal(rippleFrame(350).frame, 21); // late callback skips ahead
  assert.equal(rippleFrame(1000).done, true);
  assert.equal(rippleFrame(1800).motion, 1);
  let previous = 0;
  for (let ms = 0; ms <= 1000; ms++) {
    const { motion } = rippleFrame(ms);
    assert.ok(motion >= previous && motion <= 1);
    previous = motion;
  }
});

test('filter starts one frame before the leading band reaches the left edge at varied sizes', () => {
  for (const [columns, rows] of [[180, 55], [90, 90], [300, 40]]) {
    const geometry = rippleGeometry(columns, rows);
    let trigger = 0;
    while (!rippleApproachingLeft(columns, rows, trigger)) trigger += 1000 / 60;
    assert.ok(trigger > 0 && trigger < RIPPLE_DURATION_MS);
    const previous = rippleFrame(trigger - 1000 / 60).motion;
    const next = rippleFrame(trigger + 1000 / 60).motion;
    assert.ok(geometry.startRadius + previous * geometry.travel + geometry.band < geometry.originX);
    assert.ok(geometry.startRadius + next * geometry.travel + geometry.band >= geometry.originX);
  }
});
