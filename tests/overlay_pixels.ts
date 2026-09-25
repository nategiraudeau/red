import { createCellPainter, paintCell } from '../overlay/src/terminal';
import { RippleTrail } from '../overlay/src/ripple-trail';
import { RIPPLE_COLORS } from '../overlay/src/config';

// Run in the actual WKWebView: compare batched text state and reused backing
// storage with the original reset-and-configure-each-glyph path, pixel for pixel.
(window as any).checkSweepPixels = () => {
  const reference = document.createElement('canvas');
  const cached = document.createElement('canvas');
  const before = reference.getContext('2d')!;
  const after = cached.getContext('2d')!;
  let frames = 0;
  for (const scale of [1, 1.25, 1.5, 2, 3]) {
    cached.width = Math.ceil(320 * scale);
    cached.height = Math.ceil(160 * scale);
    const trail = new RippleTrail(40, 10, 0xdeadbeef);
    for (const time of [0, 100, 250, 500, 900, 1350, 1700, 2400, 2500, 300]) {
      reference.width = cached.width;
      reference.height = cached.height;
      after.clearRect(0, 0, cached.width, cached.height);
      const paint = createCellPainter(after, scale);
      before.fillStyle = after.fillStyle = '#ff2929';
      // Include static text, clipped runes and box junctions beneath the wave.
      [...'A─┼█.╬@'].forEach((char, column) => {
        paintCell(before, char, column, 0, scale);
        paint(char, column, 0);
      });
      trail.sample(time, (char, column, row, alpha) => {
        before.globalAlpha = after.globalAlpha = alpha;
        before.fillStyle = after.fillStyle = RIPPLE_COLORS[Math.round(Math.max(0, Math.min(1, alpha / .75)) * 255)];
        paintCell(before, char, column, row, scale);
        paint(char, column, row);
      });
      before.globalAlpha = after.globalAlpha = 1;
      const a = before.getImageData(0, 0, reference.width, reference.height).data;
      const b = after.getImageData(0, 0, cached.width, cached.height).data;
      for (let i = 0; i < a.length; i++) {
        if (a[i] !== b[i]) throw new Error(`Sweep pixels differ at scale ${scale}, time ${time}, byte ${i}: ${a[i]} != ${b[i]}`);
      }
      frames++;
    }
  }
  return frames;
};
