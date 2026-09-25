// Explicit sRGB samples approximate the compositing of a rendered crossfade,
// while animating only palette values: live controls and playheads remain live.
const palette = [
  ['--theme-dark', true],
  ['--green-channel', false],
  ['--blue-channel', false],
  ['--picker-hover', false],
  ['--picker-active', false],
  ['--picker-border', false],
  ['--picker-selected', false],
  ['--text', false],
  ['--quit-text', false],
  ['--background', false],
  ['--surface', false],
  ['--table-background', false],
  ['--table-stripe', false],
  ['--button-surface', false],
  ['--button-hover', false],
  ['--button-active', false],
  ['--fill-neutral-r', true],
  ['--fill-neutral-g', true],
  ['--fill-neutral-b', true],
  ['--hover-border', false],
  ['--base-curve', false],
  ['--error', false],
  ['--border', false],
  ['--muted', false],
  ['--accent', false],
  ['--hover', false],
  ['--selected', false],
] as const;

export function readPalette(root: HTMLElement) {
  const style = getComputedStyle(root);
  return Object.fromEntries(palette.map(([name]) => [name, style.getPropertyValue(name).trim()]));
}

export function paletteFrames(from: Record<string, string>, to: Record<string, string>): Keyframe[] {
  const changed = palette.filter(([name]) => from[name] !== to[name]);
  return Array.from({ length: 33 }, (_, index) => {
    const progress = index / 32;
    return Object.fromEntries([
      ['offset', progress],
      ...changed.map(([name, numeric]) => [name, numeric
        ? String(Number(from[name]) + (Number(to[name]) - Number(from[name])) * progress)
        : `color-mix(in srgb, ${from[name]} ${(1 - progress) * 100}%, ${to[name]})`]),
    ]);
  });
}
