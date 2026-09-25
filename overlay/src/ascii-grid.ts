// Logical character surface. Coordinates are zero-based; writes clip to bounds.
// Each Unicode code point occupies one cell (no grapheme/wide-character layout).
export class AsciiGrid {
  readonly columns: number;
  readonly rows: number;
  private readonly cells: string[][];

  constructor(columns: number, rows: number) {
    if (!Number.isInteger(columns) || !Number.isInteger(rows) || columns < 0 || rows < 0) {
      throw new RangeError('Grid dimensions must be nonnegative integers');
    }
    this.columns = columns;
    this.rows = rows;
    this.cells = Array.from({ length: rows }, () => Array<string>(columns).fill(' '));
  }

  clear(): void {
    this.cells.forEach(row => row.fill(' '));
  }

  write(column: number, row: number, text: string): void {
    if (!Number.isInteger(column) || !Number.isInteger(row)) {
      throw new RangeError('Cell coordinates must be integers');
    }
    text.split('\n').forEach((line, dy) => {
      const target = this.cells[row + dy];
      if (!target) return;
      Array.from(line).forEach((character, dx) => {
        const x = column + dx;
        if (x >= 0 && x < this.columns) target[x] = character;
      });
    });
  }

  forEachCell(visit: (character: string, column: number, row: number) => void): void {
    this.cells.forEach((line, row) => line.forEach((character, column) => {
      if (character !== ' ') visit(character, column, row);
    }));
  }
}
