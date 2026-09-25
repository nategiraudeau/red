import type { AsciiGrid } from './ascii-grid';

// Compose overlay content here. Called with a fresh blank surface on resize.
// Cells are 8 × 16 CSS pixels; grid.columns/grid.rows give the usable bounds.
export function composeOverlay(_grid: AsciiGrid): void {
  // Example: _grid.write(2, 1, 'Hello');
}
