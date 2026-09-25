import { test, expect } from 'bun:test';
import { sweepTimeline } from './sweep-timeline';
import { rippleFrame } from './ripple';
test('native timeline uses the ASCII motion and finishes tint 350ms after travel', () => {
  for (const speed of [0.5, 1, 2]) {
    const end = 1000 / speed;
    expect(sweepTimeline(0, 1600, 900, speed).channelProgress).toBe(0);
    expect(sweepTimeline(0, 1600, 900, speed).blurIntensity).toBe(0);
    for (let t = 0; t < end; t += 1000 / 60) {
      const f = sweepTimeline(t, 1600, 900, speed);
      expect(f.blurFrontRadius).toBe(f.radius);
      expect(f.blurRearRadius).toBeLessThan(f.blurFrontRadius);
      expect(f.motion).toBe(rippleFrame(t * speed).motion);
      expect(f.blurIntensity).toBeGreaterThanOrEqual(0);
      expect(f.blurIntensity).toBeLessThanOrEqual(0.15);
      expect(f.channelProgress).toBeLessThan(1);
    }
    expect(sweepTimeline(end * 0.45, 1600, 900, speed).blurIntensity).toBeCloseTo(0.15);
    const handoffStart = Math.max(0, end - 900);
    if (handoffStart > 0) expect(sweepTimeline(handoffStart - 1, 1600, 900, speed).handoff).toBe(false);
    expect(sweepTimeline(handoffStart, 1600, 900, speed).handoff).toBe(true);
    const covered = sweepTimeline(end + 200, 1600, 900, speed);
    expect(covered.settleProgress).toBe(1);
    expect(covered.channelProgress).toBeLessThan(1);
    expect(covered.handoff).toBe(true);
    const final = sweepTimeline(end + 350, 1600, 900, speed);
    const residual = sweepTimeline(end * 1.5, 1600, 900, speed);
    expect(residual.blurIntensity).toBeGreaterThan(0);
    expect(residual.blurIntensity).toBeLessThan(0.15);
    expect(residual.blurRearRadius).toBeLessThan(residual.radius);
    const earlier = sweepTimeline(end, 1600, 900, speed);
    expect(residual.blurFrontRadius).toBe(earlier.blurFrontRadius);
    expect(residual.blurRearRadius).toBeGreaterThan(earlier.blurRearRadius);
    expect(residual.finished).toBe(false);
    const blurDone = sweepTimeline(end * 2.1, 1600, 900, speed);
    expect(blurDone.blurIntensity).toBe(0);
    expect(blurDone.finished).toBe(false);
    const done = sweepTimeline(end * 2.5, 1600, 900, speed);
    expect(done.blurIntensity).toBe(0);
    expect(done.finished).toBe(true);
    expect(final.handoff).toBe(true);expect(final.channelProgress).toBe(1);expect(final.settleProgress).toBe(1);
  }
});

test('channel travel clears the entire inward feather before settlement starts', () => {
  for (const [width, height] of [[1280, 832], [3440, 1440], [1200, 1920]]) {
    for (const speed of [0.5, 1, 2]) {
      const frame = sweepTimeline(1000 / speed, width, height, speed);
      expect(frame.settleProgress).toBe(0);
      expect(frame.handoff).toBe(true);
      for (const x of [0, width]) for (const y of [0, height]) {
        const distance = Math.hypot(x - frame.originX, y - frame.originY);
        expect((frame.channelRadius - width * 0.08 - distance) / (width * 0.45)).toBeGreaterThan(1);
      }
    }
  }
});
