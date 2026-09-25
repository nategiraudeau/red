export type Point = { minute: number; intensity: number };
export const sorted = (points: readonly Point[]) => [...points].sort((a, b) => a.minute - b.minute);
export const time = (minute: number) => `${String(Math.floor(minute / 60)).padStart(2, '0')}:${String(minute % 60).padStart(2, '0')}`;
export const clamp = (value: number, min: number, max: number) => Math.max(min, Math.min(max, value));
export function curve(points: Point[], minute: number): number {
  return curveSorted(sorted(points), minute);
}
// Reuse an ascending point array when evaluating a batch of samples.
export function curveSorted(points: readonly Point[], minute: number): number {
  if (!points.length) return 0;
  const normalizedMinute = ((minute % 1440) + 1440) % 1440;
  for (let index = 0; index < points.length; index++) {
    const left = points[index];
    const right = points[(index + 1) % points.length];
    const wrapsMidnight = index === points.length - 1;
    const end = right.minute + (wrapsMidnight ? 1440 : 0);
    const sampleMinute = wrapsMidnight && normalizedMinute < left.minute
      ? normalizedMinute + 1440
      : normalizedMinute;
    if (sampleMinute >= left.minute && sampleMinute <= end) {
      const progress = (sampleMinute - left.minute) / (end - left.minute);
      return left.intensity + (right.intensity - left.intensity) * progress;
    }
  }
  return points[0].intensity;
}
export function addPoint(points: Point[]): Point[] {
  const p = sorted(points);
  let start = 0, longest = 0;
  for (let i = 0; i < p.length; i++) {
    const end = p[(i + 1) % p.length].minute + (i === p.length - 1 ? 1440 : 0);
    if (end - p[i].minute > longest) { start = p[i].minute; longest = end - start; }
  }
  if (longest < 2) throw new Error('Every minute already has a point.');
  const minute = (start + Math.floor(longest / 2)) % 1440;
  return sorted([...p, { minute, intensity: curveSorted(p, minute) }]);
}
export function movePoint(points: Point[], index: number, minute: number, intensity: number): Point[] {
  minute = clamp(Math.round(minute / 5) * 5, 0, 1439);
  if (points.some((p, i) => i !== index && p.minute === minute)) return points;
  return points.map((p, i) => i === index ? { minute, intensity: Math.round(clamp(intensity, 0, 1) * 100) / 100 } : p);
}
export function editPoint(points: Point[], index: number, field: 'minute' | 'intensity', text: string): Point[] {
  text = text.trim();
  let value: number;
  if (field === 'minute') {
    if (!/^([01]?\d|2[0-3]):[0-5]\d$/.test(text)) throw new Error('Enter a time from 00:00 to 23:59.');
    const [h, m] = text.split(':').map(Number); value = h * 60 + m;
    if (points.some((p, i) => i !== index && p.minute === value)) throw new Error(`two points cannot share ${time(value)}`);
  } else {
    const number = text.replace(/%$/, '').trim();
    value = number === '' ? NaN : Number(number);
    if (!Number.isFinite(value) || value < 0 || value > 100) throw new Error('Enter an intensity from 0 to 100%.');
    value /= 100;
  }
  return sorted(points.map((p, i) => i === index ? { ...p, [field]: value } : p));
}

export type Falloff = { green: number; blue: number };
export const channelGain = (intensity: number, midpoint: number) => {
  if (intensity <= 0) return 1;
  if (intensity >= 1 || midpoint <= 0) return 0;
  if (midpoint >= 1) return 1;
  return Math.pow(1 - intensity, Math.log(.5) / Math.log1p(-midpoint));
};
export function parseFalloff(text: string): number {
  const value = text.trim() === '' ? NaN : Number(text);
  if (!Number.isFinite(value) || value < 0 || value > 1) throw new Error('Enter a channel falloff from 0 to 1.');
  return value;
}
// Prefer the strongest rising ramp. Flat schedules still provide a horizontal rail.
export function falloffRail(points: Point[]): [Point, Point] {
  const ordered = sorted(points);
  const midnightIntensity = curveSorted(ordered, 0);
  const samples = [
    { minute: 0, intensity: midnightIntensity },
    ...ordered.filter(point => point.minute > 0),
    { minute: 1440, intensity: midnightIntensity },
  ];
  const score = (start: Point, end: Point) => {
    const intensityChange = end.intensity - start.intensity;
    const risingPreference = intensityChange > 0 ? 20000 : 0;
    return Math.abs(intensityChange) * 10000 + risingPreference + (end.minute - start.minute) / 1440;
  };
  let rail: [Point, Point] = [samples[0], samples[1]];
  for (let index = 1; index < samples.length - 1; index++) {
    const candidate: [Point, Point] = [samples[index], samples[index + 1]];
    if (score(...candidate) > score(...rail)) rail = candidate;
  }
  return rail[0].intensity > rail[1].intensity ? [rail[1], rail[0]] : rail;
}
export function falloffPosition(rail: [Point, Point], value: number): Point {
  return { minute: rail[0].minute + (rail[1].minute - rail[0].minute) * value, intensity: rail[0].intensity + (rail[1].intensity - rail[0].intensity) * value };
}
export function projectFalloff(rail: [Point, Point], minute: number, intensity: number): number {
  const dx = (rail[1].minute - rail[0].minute) / 1440 * 420;
  const dy = (rail[1].intensity - rail[0].intensity) * 104;
  const value = (((minute - rail[0].minute) / 1440 * 420) * dx + (intensity - rail[0].intensity) * 104 * dy) / (dx * dx + dy * dy);
  return Math.round(clamp(value, 0, 1) * 100) / 100;
}
