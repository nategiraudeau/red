export type Point = readonly [number, number];
export type ControlPoints = readonly [Point, Point, Point, Point];

export const SWEEP_POINTS: ControlPoints = [[0, 0], [0.52, 0.84], [-0.17, 1], [1, 1]];

export function bezierPoint(points: ControlPoints, t: number): Point {
  const u = 1 - t;
  const coordinate = (axis: 0 | 1) =>
    u ** 3 * points[0][axis] + 3 * u * u * t * points[1][axis]
    + 3 * u * t * t * points[2][axis] + t ** 3 * points[3][axis]
  ;
  return [coordinate(0), coordinate(1)];
}

// normalized-total-horizontal-travel, custom-bezier-driver/v1.
// Preserve every control coordinate. Split at x-derivative roots, accumulate
// absolute travel, then invert the selected monotonic segment in increasing t.
export function createBezierDriver(points: ControlPoints): (progress: number) => number {
  const [x0, x1, x2, x3] = points.map(point => point[0]);
  const a = 3 * (-x0 + 3 * x1 - 3 * x2 + x3);
  const b = 6 * (x0 - 2 * x1 + x2);
  const c = 3 * (x1 - x0);
  const roots: number[] = [];
  if (Math.abs(a) < 1e-12) {
    if (Math.abs(b) >= 1e-12) roots.push(-c / b);
  } else {
    const discriminant = b * b - 4 * a * c;
    if (discriminant >= 0) {
      const d = Math.sqrt(discriminant);
      roots.push((-b - d) / (2 * a), (-b + d) / (2 * a));
    }
  }
  const boundaries = [0, ...new Set(roots.filter(t => t > 0 && t < 1).sort((l, r) => l - r)), 1];
  const segments = boundaries.slice(1).map((end, index) => {
    const start = boundaries[index];
    const x = bezierPoint(points, start)[0];
    const length = Math.abs(bezierPoint(points, end)[0] - x);
    return { start, end, x, length };
  });
  const total = segments.reduce((sum, segment) => sum + segment.length, 0);
  if (total === 0) throw new RangeError('Horizontal-travel timing requires nonzero horizontal travel');
  return progress => {
    const p = Math.max(0, Math.min(1, progress));
    if (p === 0) return points[0][1];
    if (p === 1) return points[3][1];
    let remaining = p * total;
    for (const segment of segments) {
      if (segment.length === 0) continue;
      if (remaining > segment.length) { remaining -= segment.length; continue; }
      let low = segment.start;
      let high = segment.end;
      for (let iteration = 0; iteration < 60; iteration++) {
        const t = (low + high) / 2;
        const travel = Math.abs(bezierPoint(points, t)[0] - segment.x);
        if (travel < remaining) low = t;
        else high = t;
      }
      return bezierPoint(points, (low + high) / 2)[1];
    }
    return points[3][1];
  };
}

export const sweepDriver = createBezierDriver(SWEEP_POINTS);
