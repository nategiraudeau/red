import { rippleFrame, rippleGeometry, rippleCell, RIPPLE_FPS, RIPPLE_DURATION_MS } from './ripple.ts';
import { createBezierDriver, sweepDriver } from './bezier-driver.ts';
import { runeNoise, runeStrength } from './rune-noise.ts';

export const TRAIL_DURATION_MS = 1500;
export const RIPPLE_TOTAL_DURATION_MS = RIPPLE_DURATION_MS + TRAIL_DURATION_MS;
import { CRESCENT_GLYPHS, TRAIL_GLYPHS } from './glyphs.ts';

// These x controls are monotonic, so horizontal-travel inversion is exactly
// the CSS cubic-bezier timing rule. Precompute to keep per-cell fading cheap.
const tailDriver = createBezierDriver([[0, 0], [0.16, 0.7], [0.3, 1], [1, 1]]);
const fadeTable = Array.from({ length: 4097 }, (_, i) => 1 - tailDriver(i / 4096));
export function tailOpacity(age: number): number {
  const position = Math.max(0, Math.min(1, age)) * 4096;
  const index = Math.floor(position);
  const fraction = position - index;
  return fadeTable[index] + ((fadeTable[index + 1] ?? 0) - fadeTable[index]) * fraction;
}

// Keep all 24 visible shades, plus an explicit transparent blank endpoint.
export function tailAppearance(intensity: number, glyphIntensity = intensity): { char: string; opacity: number } {
  const ramp = ' ' + TRAIL_GLYPHS;
  const value = Math.max(0, Math.min(1, intensity));
  // Noise only shifts rune selection; the original eased opacity still controls
  // visibility, including the transparent endpoint and the final fading dot.
  const shade = Math.max(0, Math.min(1, glyphIntensity));
  const char = value === 0 ? ' ' : ramp[Math.max(1, Math.ceil(shade * TRAIL_GLYPHS.length))];
  return { char, opacity: value };
}

// Invert the supplied monotonic output using a dense timing table. The driver
// itself still follows total horizontal travel. This table only finds when the
// crest reaches a cell, independently of rendered frames (no stamped bands).
const motionTable = Array.from({ length: 2049 }, (_, i) => sweepDriver(i / 2048));
function arrivalTime(motion: number): number {
  let low = 0, high = motionTable.length - 1;
  while (high - low > 1) {
    const middle = (low + high) >> 1;
    if (motionTable[middle] < motion) low = middle;
    else high = middle;
  }
  const fraction = (motion - motionTable[low]) / (motionTable[high] - motionTable[low]);
  return (low + fraction) / 2048 * RIPPLE_DURATION_MS;
}

// One continuous intensity field for both crescent and residue. Every cell
// rises as the front reaches it, then decays locally after the crest passes.
// Character selection is the last step, never stored or repeatedly stamped.
export class RippleTrail {
  private cells: { entry: number; peak: number; arrivedAt: number }[] = [];
  constructor(readonly columns: number, readonly rows: number, private readonly seed = 0) {
    const geometry = rippleGeometry(columns, rows);
    for (let row = 0; row < rows; row++) {
      for (let column = 0; column < columns; column++) {
        const { distance, rowBand } = rippleCell(geometry, column, row);
        const peak = (distance - geometry.startRadius) / geometry.travel;
        this.cells.push({ entry: peak - rowBand / geometry.travel, peak, arrivedAt: arrivalTime(peak) });
      }
    }
  }

  sample(elapsedMs: number, paint: (char: string, column: number, row: number, alpha: number) => void): void {
    const elapsed = Math.max(0, Math.floor(elapsedMs * RIPPLE_FPS / 1000)) * 1000 / RIPPLE_FPS;
    if (elapsed <= 0 || elapsed >= RIPPLE_TOTAL_DURATION_MS) return;
    const { motion } = rippleFrame(elapsed + 1e-7);
    this.cells.forEach((cell, key) => {
      if (motion <= cell.entry) return;
      let intensity: number;
      if (elapsed < cell.arrivedAt) {
        const rise = Math.max(0, Math.min(1, (motion - cell.entry) / (cell.peak - cell.entry)));
        intensity = rise * rise * (3 - 2 * rise);
      } else {
        const age = Math.min(1, (elapsed - cell.arrivedAt) / TRAIL_DURATION_MS);
        intensity = tailOpacity(age);
      }
      if (intensity <= 0) return;
      const column = key % this.columns;
      const row = Math.floor(key / this.columns);
      const glyphIntensity = runeStrength(intensity, runeNoise(column, row, elapsed, this.seed));
      // Blend down across the crescent's rear half; outside that original
      // band the residual characters use exactly 40% of the sweep opacity.
      const behind = Math.max(0, Math.min(1, (motion - cell.peak) / (cell.peak - cell.entry)));
      const appearance = behind < 1
        ? { char: CRESCENT_GLYPHS[Math.min(CRESCENT_GLYPHS.length - 1, Math.floor(glyphIntensity * CRESCENT_GLYPHS.length))], opacity: intensity }
        : tailAppearance(intensity, glyphIntensity);
      const blend = behind * behind * (3 - 2 * behind);
      const opacityScale = 1 - 0.6 * blend;
      paint(appearance.char, column, row, 0.75 * opacityScale * appearance.opacity);
    });
  }
}
