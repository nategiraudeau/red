import { CRESCENT_GLYPHS } from './glyphs.ts';
import { sweepDriver } from './bezier-driver.ts';
import type { AsciiGrid } from './ascii-grid';
import { CELL_HEIGHT, CELL_WIDTH } from './terminal.ts';

export const RIPPLE_DURATION_MS = 1000;
export const RIPPLE_FPS = 60;

export const RIPPLE_FRAMES = RIPPLE_DURATION_MS * RIPPLE_FPS / 1000;

// Pure clock-to-frame mapping, shared by any renderer (canvas or terminal).
// Skip missed frames rather than slowing the animation down.
export function rippleFrame(elapsedMs: number) {
  const frame = Math.min(RIPPLE_FRAMES, Math.max(0, Math.floor(elapsedMs * RIPPLE_FRAMES / RIPPLE_DURATION_MS)));
  const progress = frame / RIPPLE_FRAMES;
  const motion = sweepDriver(progress);
  return { frame, progress, motion, done: frame === RIPPLE_FRAMES };
}

// Shared geometry for the character preview and continuous wave envelope.
export function rippleGeometry(columns: number, rows: number) {
  const width = columns * CELL_WIDTH;
  const height = rows * CELL_HEIGHT;
  const offset = Math.max(width * 0.45, height * 0.8);
  const originX = width + offset;
  const originY = height / 2;
  const band = 3 * Math.max(48, Math.min(120, height * 0.1));
  const startRadius = offset - band;
  const endRadius = Math.hypot(originX, height / 2) + band;
  return { height, originX, originY, band, startRadius, travel: endRadius - startRadius };
}

export function rippleCell(geometry: ReturnType<typeof rippleGeometry>, column: number, row: number) {
  const { originX, originY, height, band } = geometry;
  const vertical = ((row + 0.5) * CELL_HEIGHT - originY) / (height / 2);
  const rowBand = band * (0.25 + 0.75 * Math.sqrt(Math.max(0, 1 - vertical * vertical)));
  const distance = Math.hypot((column + 0.5) * CELL_WIDTH - originX, (row + 0.5) * CELL_HEIGHT - originY);
  return { distance, rowBand };
}

export function composeRipple(grid: AsciiGrid, progress: number): void {
  if (progress <= 0 || progress >= 1 || !grid.columns || !grid.rows) return;
  const geometry = rippleGeometry(grid.columns, grid.rows);
  const radius = geometry.startRadius + progress * geometry.travel;
  for (let row = 0; row < grid.rows; row++) {
    for (let column = 0; column < grid.columns; column++) {
      const { distance, rowBand } = rippleCell(geometry, column, row);
      const strength = 1 - Math.abs(distance - radius) / rowBand;
      if (strength > 0) {
        const shade = Math.min(CRESCENT_GLYPHS.length - 1, Math.floor(strength * CRESCENT_GLYPHS.length));
        grid.write(column, row, CRESCENT_GLYPHS[shade]);
      }
    }
  }
}

// Start the tint one animation frame before the leading band touches the left edge.
export function rippleApproachingLeft(columns: number, rows: number, elapsedMs: number): boolean {
  const geometry = rippleGeometry(columns, rows);
  const motion = rippleFrame(elapsedMs + 1000 / RIPPLE_FPS).motion;
  return geometry.startRadius + motion * geometry.travel + geometry.band >= geometry.originX;
}
