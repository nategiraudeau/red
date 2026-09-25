import assert from 'node:assert/strict';
import test from 'node:test';
import { bezierPoint, createBezierDriver, SWEEP_POINTS, sweepDriver, type ControlPoints } from './bezier-driver.ts';

// Independent polyline integration of absolute horizontal travel. This also
// catches accidentally using t=p, clamping x controls, or skipping reversals.
function reference(points: ControlPoints, progress: number): number {
  const steps = 30000;
  const samples = [{ travel: 0, y: points[0][1] }];
  let previousX = points[0][0];
  let travel = 0;
  for (let i = 1; i <= steps; i++) {
    const [x, y] = bezierPoint(points, i / steps);
    travel += Math.abs(x - previousX);
    samples.push({ travel, y });
    previousX = x;
  }
  const target = progress * travel;
  const index = samples.findIndex(sample => sample.travel >= target);
  if (index === 0) return samples[0].y;
  const a = samples[index - 1], b = samples[index];
  return a.y + (b.y - a.y) * (target - a.travel) / (b.travel - a.travel);
}

test('exact supplied controls follow horizontal travel rather than CSS approximation', () => {
  assert.equal(SWEEP_POINTS[2][0], -.17);
  assert.equal(sweepDriver(-1), 0);
  assert.equal(sweepDriver(2), 1);
  for (const p of [.1, .25, .5, .75, .9]) {
    assert.ok(Math.abs(sweepDriver(p) - reference(SWEEP_POINTS, p)) < 1e-7);
  }
  const css = createBezierDriver([[0, 0], [.52, .84], [0, 1], [1, 1]]);
  assert.ok(Math.abs(sweepDriver(.25) - css(.25)) > .01);
  assert.ok(Math.abs(sweepDriver(.25) - bezierPoint(SWEEP_POINTS, .25)[1]) > .01);
});

test('reversed horizontal segments are traversed in increasing t without output clamping', () => {
  const points: ControlPoints = [[0, 0], [1.4, 2], [-.5, 2], [1, 1]];
  const driver = createBezierDriver(points);
  for (const p of [.1, .3, .5, .7, .9]) {
    assert.ok(Math.abs(driver(p) - reference(points, p)) < 1e-7);
  }
  assert.ok(driver(.5) > 1);
});
