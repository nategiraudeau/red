import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseFalloff, channelGain, falloffRail, falloffPosition, projectFalloff, addPoint, curve, editPoint, movePoint } from './curve.ts';

test('interpolates through midnight, including a constant one-point curve', () => {
  assert.equal(curve([{ minute: 360, intensity: 0 }, { minute: 1080, intensity: 1 }], 0), .5);
  assert.equal(curve([{ minute: 123, intensity: .37 }], 1400), .37);
});
test('adding a point preserves the entire curve, including odd midnight spans', () => {
  for (const original of [[{ minute: 123, intensity: .37 }], [{ minute: 300, intensity: .1 }, { minute: 1021, intensity: .9 }]]) {
    const next = addPoint(original);
    assert.equal(next.length, original.length + 1);
    for (let minute = 0; minute < 1440; minute++) assert.ok(Math.abs(curve(original, minute) - curve(next, minute)) < 1e-12);
  }
});
test('dragging snaps, clamps, and rejects collisions without mutating the source', () => {
  const original = [{ minute: 0, intensity: 0 }, { minute: 360, intensity: 1 }];
  assert.equal(movePoint(original, 1, 1, .5), original);
  assert.deepEqual(movePoint(original, 1, 1439, 1.4)[1], { minute: 1439, intensity: 1 });
  assert.deepEqual(movePoint(original, 1, 373, .456)[1], { minute: 375, intensity: .46 });
  assert.equal(original[1].minute, 360);
});
test('precise editing validates times and percentages and permits any minute', () => {
  const original = [{ minute: 0, intensity: 0 }, { minute: 360, intensity: 1 }];
  assert.equal(editPoint(original, 1, 'minute', '06:01')[1].minute, 361);
  assert.equal(editPoint(original, 1, 'intensity', '42.5%')[1].intensity, .425);
  for (const text of ['24:00', '6:60', 'no', '00:00']) assert.throws(() => editPoint(original, 1, 'minute', text));
  for (const text of ['', 'NaN', '-1', '101', 'abc']) assert.throws(() => editPoint(original, 1, 'intensity', text));
});

test('channel falloff preserves endpoints and independently controls half output', () => {
  for (const midpoint of [.1, .3, .5, .7, .9]) {
    assert.equal(channelGain(0, midpoint), 1);
    assert.equal(channelGain(1, midpoint), 0);
    assert.ok(Math.abs(channelGain(midpoint, midpoint) - .5) < 1e-12);
  }
  assert.ok(channelGain(.4, .3) < channelGain(.4, .7));
  assert.ok(Math.abs(channelGain(.4, .5) - .6) < 1e-12);
});
test('handles remain attached and project correctly on rising, falling, flat and midnight curves', () => {
  for (const points of [
    [{ minute: 0, intensity: 0 }, { minute: 1000, intensity: 1 }],
    [{ minute: 0, intensity: 1 }, { minute: 1439, intensity: 0 }],
    [{ minute: 123, intensity: .4 }],
    [{ minute: 300, intensity: .2 }, { minute: 1200, intensity: .8 }],
  ]) {
    const rail = falloffRail(points);
    for (const value of [0, .1, .5, .9, 1]) {
      const anchor = falloffPosition(rail, value);
      assert.ok(Math.abs(curve(points, anchor.minute) - anchor.intensity) < 1e-12);
      assert.equal(projectFalloff(rail, anchor.minute, anchor.intensity), value);
    }
  }
});

test('manual falloff accepts zero and precise values, rejects invalid input', () => {
  for (const value of ['0', '0.025', '0.99', '1']) assert.equal(parseFalloff(value), Number(value));
  for (const value of ['', ' ', 'NaN', 'Infinity', '-0.1', '1.01', 'oops']) assert.throws(() => parseFalloff(value));
  for (const midpoint of [0, .01, .99, 1]) {
    assert.equal(channelGain(0, midpoint), 1);
    assert.equal(channelGain(1, midpoint), 0);
  }
  assert.equal(channelGain(.01, 0), 0);
  assert.equal(channelGain(.99, 1), 1);
});
