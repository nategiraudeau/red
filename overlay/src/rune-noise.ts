import { CELL_WIDTH, CELL_HEIGHT } from './terminal.ts';

function lattice(x: number, y: number, seed: number): number {
  let hash = Math.imul(x, 374761393) ^ Math.imul(y, 668265263) ^ seed;
  hash = Math.imul(hash ^ (hash >>> 13), 1274126177);
  return ((hash ^ (hash >>> 16)) >>> 0) / 4294967295 * 2 - 1;
}

const smooth = (t: number) => t * t * t * (t * (t * 6 - 15) + 10);
const mix = (a: number, b: number, t: number) => a + (b - a) * t;

function noise(x: number, y: number, seed: number): number {
  const ix = Math.floor(x), iy = Math.floor(y);
  const sx = smooth(x - ix), sy = smooth(y - iy);
  return mix(
    mix(lattice(ix, iy, seed), lattice(ix + 1, iy, seed), sx),
    mix(lattice(ix, iy + 1, seed), lattice(ix + 1, iy + 1, seed), sx),
    sy,
  );
}

// Broad, pixel-proportioned patches drift slowly through a warped field.
// Sampling absolute time keeps skipped frames and resizing free of flicker.
export function runeNoise(column: number, row: number, elapsedMs: number, seed = 0): number {
  const time = elapsedMs / 1000;
  const x = (column + 0.5) * CELL_WIDTH / 160 + time * 0.16;
  const y = (row + 0.5) * CELL_HEIGHT / 160 - time * 0.11;
  const warpX = noise(x * 0.55 + 17, y * 0.55 - 9, seed ^ 0x68bc21eb);
  const warpY = noise(x * 0.55 - 31, y * 0.55 + 23, seed ^ 0x02e5be93);
  return noise(x + warpX * 0.45, y + warpY * 0.45, seed);
}

// Vary glyph density without changing the light envelope. Both endpoints stay
// exact, so the crest stays dense and the last rune still fades down to a dot.
export function runeStrength(intensity: number, variation: number): number {
  return Math.pow(Math.max(0, Math.min(1, intensity)), Math.pow(2, variation * 1.8));
}
