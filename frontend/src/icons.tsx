import { Palette, Check, CircleDot, Eye, Keyboard, Minus, Pause, Play, Plus, Spline, Square, TriangleAlert, X, createLucideIcon } from 'lucide-react';

export const iconStrokeWidth = 2.25;

// Red's custom Lucide icon: a setting sun with gently uneven water ripples.
export const RedSunset = createLucideIcon('RedSunset', [
  ['path', { d: 'M2 14h20', key: 'horizon' }],
  ['path', { d: 'M18 14a6 6 0 0 0-12 0', key: 'sun' }],
  ['path', { d: 'M12 3v2', key: 'top-ray' }],
  ['path', { d: 'm4.22 6.22 1.42 1.42', key: 'left-ray' }],
  ['path', { d: 'm19.78 6.22-1.42 1.42', key: 'right-ray' }],
  ['path', { d: 'M7 18c1.6-.6 2.8.6 4.5 0s3.4-.5 5.5 0', key: 'ripple' }],
  ['path', { d: 'M10 21c1.2-.4 2.5.4 4 0', key: 'small-ripple' }],
]);

export const icons = {
  palette: Palette, check: Check, play: Play, pause: Pause, eye: Eye, stop: Square, plus: Plus,
  minus: Minus, close: X, keyboard: Keyboard, record: CircleDot,
  curve: Spline, warning: TriangleAlert, 'red-sunset': RedSunset,
};

export function Icon({ name }: { name: keyof typeof icons }) {
  const Component = icons[name];
  return <Component size={17} strokeWidth={iconStrokeWidth} aria-hidden="true" />;
}
