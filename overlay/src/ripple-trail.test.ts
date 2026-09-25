import assert from 'node:assert/strict';
import test from 'node:test';
import { RippleTrail, TRAIL_DURATION_MS, RIPPLE_TOTAL_DURATION_MS, tailOpacity, tailAppearance } from './ripple-trail.ts';
import { RIPPLE_DURATION_MS } from './ripple.ts';

function sample(trail: RippleTrail, time: number) {
  const cells: [string, number, number, number][] = [];
  trail.sample(time, (...cell) => cells.push(cell));
  return cells;
}

test('cell residue fades after passage and clears', () => {
  const trail = new RippleTrail(60, 25);
  const first = sample(trail, RIPPLE_DURATION_MS * .5);
  const later = sample(trail, RIPPLE_DURATION_MS * .5 + TRAIL_DURATION_MS * .1);
  assert.ok(first.length > 0 && later.length > 0);
  assert.ok(first.every(([, , , alpha]) => alpha <= 0.75 * 0.4 + 1e-12));
  assert.ok(sample(new RippleTrail(60, 25), RIPPLE_DURATION_MS * .3).some(([, , , alpha]) => alpha > 0.75 * 0.4));
  const totalAlpha = (cells: typeof first) => cells.reduce((sum, cell) => sum + cell[3], 0);
  assert.ok(totalAlpha(later) < totalAlpha(first));
  assert.deepEqual(sample(trail, RIPPLE_TOTAL_DURATION_MS), []);
});

test('skipped rendering preserves departure times and replay clears residue', () => {
  const stepped = new RippleTrail(60, 25);
  for (let time = 0; time < 900; time += 17) sample(stepped, time);
  assert.deepEqual(sample(stepped, 900), sample(new RippleTrail(60, 25), 900));
  assert.deepEqual(sample(stepped, 0), []);
});

test('wave is drawn once per cell with a smooth connected intensity envelope', () => {
  const trail = new RippleTrail(120, 40);
  const cells = sample(trail, RIPPLE_DURATION_MS * .5);
  const keys = cells.map(([, col, row]) => `${col},${row}`);
  assert.equal(new Set(keys).size, cells.length);
  const middle = new Map(cells.filter(([, , row]) => row === 20).map(([, col, , alpha]) => [col, alpha]));
  const columns = [...middle.keys()];
  assert.ok(columns.length > 10);
  // No gaps and no repeated bright/dark stripes through the wave.
  for (let col = Math.min(...columns); col < Math.max(...columns); col++) {
    assert.ok(middle.has(col) && middle.has(col + 1));
    assert.ok(Math.abs(middle.get(col)! - middle.get(col + 1)!) < .12);
  }
});

test('tail fade follows cubic-bezier(0.16, 0.7, 0.3, 1)', () => {
  assert.equal(tailOpacity(0), 1);
  assert.equal(tailOpacity(1), 0);
  // At Bézier t=.5, x=.2975 and y=.7625; opacity is 1-y.
  assert.ok(Math.abs(tailOpacity(.2975) - .2375) < 1e-6);
  let previous = 1;
  for (let i = 0; i <= 1000; i++) {
    const opacity = tailOpacity(i / 1000);
    assert.ok(opacity <= previous && opacity >= 0);
    previous = opacity;
  }
});

test('tail character and actual opacity reach blank together without a pop', () => {
  assert.deepEqual(tailAppearance(0), { char: ' ', opacity: 0 });
  assert.deepEqual(tailAppearance(.039), { char: '.', opacity: .039 });
  const lastDot = tailAppearance(.000001);
  assert.equal(lastDot.char, '.');
  assert.ok(lastDot.opacity > 0 && lastDot.opacity < .00001);
  assert.equal(tailAppearance(1).opacity, 1);
  let previous = 0;
  for (let i = 0; i <= 1000; i++) {
    const { char, opacity } = tailAppearance(i / 1000);
    assert.ok(opacity >= previous && opacity <= 1);
    if (char === ' ') assert.equal(opacity, 0);
    previous = opacity;
  }
});

test('each rune keyframe shares the exact eased opacity value', () => {
  for (let frame = 0; frame <= 108; frame++) {
    const eased = tailOpacity(frame / 108);
    const appearance = tailAppearance(eased);
    assert.equal(appearance.opacity, eased);
    assert.equal(appearance.char === ' ', eased === 0);
  }
});

test('tail fades across the screen right-to-left rather than uniformly', () => {
  const trail = new RippleTrail(180, 56);
  const probes = [18, 54, 90, 126, 162];
  const rowAt = (time: number) => {
    const row = new Map<number, { char: string; alpha: number }>();
    trail.sample(time, (char, col, rowIndex, alpha) => {
      if (rowIndex === 28) row.set(col, { char, alpha });
    });
    return probes.map(col => row.get(col) ?? { char: ' ', alpha: 0 });
  };
  const middle = rowAt(700);
  const late = rowAt(900);
  for (const row of [middle, late]) {
    for (let i = 1; i < row.length; i++) assert.ok(row[i - 1].alpha > row[i].alpha);
    assert.ok(new Set(row.map(cell => cell.char)).size > 1);
  }
  const early = rowAt(300);
  assert.ok(early[0].alpha - early[4].alpha > .09); // visible gradient early, not just at the end
  assert.ok(late[0].alpha - late[4].alpha > .01);
  const clearing = rowAt(1700);
  assert.ok(clearing[0].alpha > 0);
  assert.equal(clearing[4].alpha, 0);
});
