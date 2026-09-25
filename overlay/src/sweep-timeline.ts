import { sweepDriver } from './bezier-driver.ts';
import { rippleFrame, rippleGeometry, RIPPLE_DURATION_MS } from './ripple.ts';
import { tailOpacity, RIPPLE_TOTAL_DURATION_MS } from './ripple-trail.ts';
import { CELL_WIDTH, CELL_HEIGHT } from './terminal.ts';

export const HANDOFF_LEAD_MS = 900;
export const CHANNEL_COVERAGE_MS = 200;
export const FILTER_SETTLE_MS = 350; // real time, independent of animation speed
export function sweepTimeline(elapsedMs: number, width: number, height: number, speed: number) {
  const durationMs = RIPPLE_DURATION_MS / speed;
  const elapsed = Math.max(0, elapsedMs);
  const { motion } = rippleFrame(elapsed * speed);
  const geometry = rippleGeometry(Math.max(1, Math.floor(width / CELL_WIDTH)), Math.max(1, Math.floor(height / CELL_HEIGHT)));
  // The ASCII endpoint clears its narrow band, not the channel's wide inward
  // feather. Give channel coverage its own longer path using the same motion.
  const farthestCorner = Math.hypot(
    Math.max(Math.abs(geometry.originX), Math.abs(width - geometry.originX)),
    Math.max(Math.abs(geometry.originY), Math.abs(height - geometry.originY)),
  );
  const channelEnd = farthestCorner + width * (0.08 + 0.45 + 0.05);
  const tailDuration = RIPPLE_TOTAL_DURATION_MS / speed;
  const blurDuration = tailDuration * 0.84;
  const blurProgress = Math.min(1, elapsed / blurDuration);
  const blurMotion = sweepDriver(blurProgress);
  const rise = Math.min(1, elapsed / (durationMs * 0.45));
  const fade = tailOpacity(Math.max(0, (elapsed - durationMs * 0.45) / (blurDuration - durationMs * 0.45)));
  const settle = Math.max(0, Math.min(1, (elapsed - durationMs) / CHANNEL_COVERAGE_MS));
  return {
    elapsedMs: elapsed, durationMs, viewportWidth: width, viewportHeight: height, ...geometry,
    radius: geometry.startRadius + motion * geometry.travel,
    channelRadius: geometry.startRadius + motion * (channelEnd - geometry.startRadius),
    motion,
    channelProgress: sweepDriver(Math.min(1, elapsed / (durationMs + FILTER_SETTLE_MS))),
    blurIntensity: 0.15 * rise * rise * (3 - 2 * rise) * fade,
    blurFrontRadius: geometry.startRadius + motion * geometry.travel,
    blurRearRadius: geometry.startRadius + blurMotion * geometry.travel - width * 0.12,
    totalDurationMs: Math.max(tailDuration, durationMs + FILTER_SETTLE_MS),
    finished: elapsed >= Math.max(tailDuration, durationMs + FILTER_SETTLE_MS),
    settleProgress: settle * settle * (3 - 2 * settle),
    handoff: elapsed >= Math.max(0, durationMs - HANDOFF_LEAD_MS),
  };
}
