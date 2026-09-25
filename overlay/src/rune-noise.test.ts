import assert from 'node:assert/strict';
import test from 'node:test';
import { runeNoise, runeStrength } from './rune-noise.ts';
import { RippleTrail } from './ripple-trail.ts';

test('rune field varies in broad patches and stays continuous between frames', () => {
  const values: number[] = [];
  for (let row = 0; row < 50; row++) {
    for (let col = 0; col < 120; col++) {
      const value = runeNoise(col, row, 500, 42);
      values.push(value);
      assert.ok(Math.abs(value - runeNoise(col + 1, row, 500, 42)) < .4);
      assert.ok(Math.abs(value - runeNoise(col, row + 1, 500, 42)) < .7);
      assert.ok(Math.abs(value - runeNoise(col, row, 500 + 1000 / 60, 42)) < .025);
      assert.ok(value >= -1 && value <= 1);
    }
  }
  assert.ok(Math.max(...values) - Math.min(...values) > 1);
});

test('rune modulation preserves the crest and fade endpoints', () => {
  for (let noise = -1; noise <= 1; noise += .1) {
    assert.equal(runeStrength(0, noise), 0);
    assert.equal(runeStrength(1, noise), 1);
    assert.ok(runeStrength(.000001, noise) > 0);
    assert.ok(runeStrength(.5, noise) > 0 && runeStrength(.5, noise) < 1);
  }
});

test('seeds change both rune ramps without altering coverage, opacity, or skipped-frame results', () => {
  const sample = (trail: RippleTrail, time: number) => {
    const cells: [string, number, number, number][] = [];
    trail.sample(time, (...cell) => cells.push(cell));
    return cells;
  };
  for (const time of [200, 900]) {
    const trail = new RippleTrail(120, 40, 42);
    const first = sample(trail, time);
    const other = sample(new RippleTrail(120, 40, 73), time);
    assert.deepEqual(first.map(cell => cell.slice(1)), other.map(cell => cell.slice(1)));
    assert.ok(first.some((cell, index) => cell[0] !== other[index][0]));
    for (let frame = 0; frame < time; frame += 17) sample(trail, frame);
    assert.deepEqual(sample(trail, time), first);
  }
});
