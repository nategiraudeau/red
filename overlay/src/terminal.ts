import { OVERLAY_FONT_WEIGHT } from './config.ts';

// A small Unicode cell renderer. Text uses Menlo; terminal line/block glyphs
// reach exact cell boundaries so font bearings and antialiasing cannot open seams.
export const CELL_WIDTH = 8;
export const CELL_HEIGHT = 16;

// left, right, up, down connectivity, including corners and T junctions.
const connections: Record<string, readonly boolean[]> = {
  '─': [true, true, false, false], '│': [false, false, true, true],
  '┼': [true, true, true, true],
  '┌': [false, true, false, true], '┐': [true, false, false, true],
  '└': [false, true, true, false], '┘': [true, false, true, false],
  '├': [false, true, true, true], '┤': [true, false, true, true],
  '┬': [true, true, false, true], '┴': [true, true, true, false],
};

function prepareText(context: CanvasRenderingContext2D, scale: number): void {
  context.font = `${OVERLAY_FONT_WEIGHT} ${13 * scale}px Menlo, monospace`;
  context.textAlign = 'center';
  context.textBaseline = 'middle';
}

// The caller owns the context's text state for this batch. Clipping, placement,
// antialiasing and per-cell alpha still use the original direct renderer.
export function createCellPainter(context: CanvasRenderingContext2D, scale: number) {
  prepareText(context, scale);
  return (character: string, column: number, row: number): void => {
    paintCell(context, character, column, row, scale, true);
  };
}

export function paintCell(
  context: CanvasRenderingContext2D,
  character: string,
  column: number,
  row: number,
  scale: number,
  textPrepared = false,
): void {
  const x = Math.round(column * CELL_WIDTH * scale);
  const y = Math.round(row * CELL_HEIGHT * scale);
  const width = Math.round((column + 1) * CELL_WIDTH * scale) - x;
  const height = Math.round((row + 1) * CELL_HEIGHT * scale) - y;
  const stroke = Math.max(1, Math.round(scale * 2));
  const cx = x + Math.floor((width - stroke) / 2);
  const cy = y + Math.floor((height - stroke) / 2);
  if (character === ' ') return;
  if (character === '█') {
    context.fillRect(x, y, width, height);
    return;
  }
  const arms = connections[character];
  if (arms) {
    if (arms[0]) context.fillRect(x, cy, cx - x + stroke, stroke);
    if (arms[1]) context.fillRect(cx, cy, x + width - cx, stroke);
    if (arms[2]) context.fillRect(cx, y, stroke, cy - y + stroke);
    if (arms[3]) context.fillRect(cx, cy, stroke, y + height - cy);
    return;
  }
  context.save();
  context.beginPath();
  context.rect(x, y, width, height);
  context.clip();
  if (!textPrepared) prepareText(context, scale);
  context.fillText(character, x + width / 2, y + height / 2, width);
  context.restore();
}
