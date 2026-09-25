import { memo } from 'react';
import { clamp, type Point } from './curve';

// Reserve 30% of the opacity for a soft tail.
const endTimeBlurLevels = [0, 0.5, 1.5, 3.5, 7];
const opacityStops = Array.from({ length: 41 }, (_, index) => {
  const offset = index / 40;
  const end = Math.exp(-8);
  const body = (Math.exp(-8 * offset ** 2.5) - end) / (1 - end);
  const tail = (1 - offset) ** 1.2;
  return { offset, opacity: .8 * (.7 * body + .3 * tail) };
});
// Sample a Gaussian falloff, tapering the far edge to zero without a visible cutoff.
const ambientFalloff = Array.from({ length: 49 }, (_, i) => {
  const radius = i / 48;
  const taper = 1 - radius * radius * (3 - 2 * radius);
  return { radius, alpha: Math.exp(-3.5 * radius * radius) * taper };
});
export const ambientGlow = `radial-gradient(ellipse 450px 290px at 26px 28px, ${ambientFalloff.map(({ radius, alpha }) =>
  `rgba(247, 22, 60, ${(alpha * .14).toFixed(5)}) ${(radius * 100).toFixed(3)}%`
).join(', ')})`;

// Match the existing 476 × 152 graph, with the same plot margins.
export const x = (minute: number) => 40 + minute / 1440 * 420;
export const y = (intensity: number) => 120 - intensity * 104;
export const curvePath = (points: readonly Point[], midnight: number, factor: number) =>
  `M40 ${y(midnight * factor)} ${points.map(p => `L${x(p.minute)} ${y(p.intensity * factor)}`).join(' ')} L460 ${y(midnight * factor)}`;
type GainSample = { minute: number; green: number; blue: number };

export const EndTimeDefinitions = memo(function EndTimeDefinitions() {
  return <>
    {/* Crossfade progressively stronger blur across the full label, accelerating near the edge. */}
    {endTimeBlurLevels.map((blur, layer) => <g key={layer}>
      <linearGradient id={`end-time-${layer}`} gradientUnits="userSpaceOnUse" x1="443" x2="476">
        {Array.from({ length: 33 }, (_, i) => {
          const t = i / 32;
          const position = t * t * (endTimeBlurLevels.length - 1);
          const distance = Math.min(1, Math.abs(position - layer));
          const blend = 1 - distance * distance * (3 - 2 * distance);
          const fadeProgress = Math.max(0, (t - .2) / .8);
          const fade = (1 - fadeProgress * fadeProgress * (3 - 2 * fadeProgress)) ** 1.5;
          return <stop key={i} offset={t} stopColor="white" stopOpacity={blend * fade} />;
        })}
      </linearGradient>
      <mask id={`end-time-${layer}-mask`} maskUnits="userSpaceOnUse" x="420" y="106" width="56" height="46" style={{ maskType: 'alpha' }}>
        <rect x="420" y="106" width="56" height="46" fill={`url(#end-time-${layer})`} />
      </mask>
      {blur > 0 && <filter id={`end-time-${layer}-blur`} filterUnits="userSpaceOnUse" x="410" y="100" width="100" height="80">
        <feGaussianBlur stdDeviation={blur} />
      </filter>}
    </g>)}
  </>;
});

export const CurveFillGradient = memo(function CurveFillGradient({ samples: gainSamples }: { samples: GainSample[] }) {
  return <>
    <linearGradient id="curve-fill" gradientUnits="userSpaceOnUse" x1="40" y1="0" x2="460" y2="0" colorInterpolation="sRGB">
      {gainSamples.map(({ minute, green, blue }) => {
        // Emphasize channel separation only in the fill, preserving equal-gain colors.
        const midpoint = (green + blue) / 2;
        const visualGreen = clamp(midpoint + (green - midpoint) * 1.35, 0, 1);
        const visualBlue = clamp(midpoint + (blue - midpoint) * 1.35, 0, 1);
        // Fade toward the theme’s neutral color as channel gains approach 1.
        const color = `rgb(calc(247 * ${1 - midpoint} + var(--fill-neutral-r) * ${midpoint}), calc(60 * ${1 - visualGreen} + var(--fill-neutral-g) * ${visualGreen}), calc(75 * ${1 - visualBlue} + var(--fill-neutral-b) * ${visualBlue}))`;
        return <stop key={minute} offset={minute / 1440} stopColor={color} />;
      })}
    </linearGradient>
  </>;
});

export const CurveOpacityGradient = memo(function CurveOpacityGradient({ shift: gradientShift }: { shift: number }) {
  return <>
    <linearGradient id="curve-opacity" gradientUnits="userSpaceOnUse" x1="0" y1={16 + gradientShift} x2="0" y2={120 + gradientShift}>
      {opacityStops.map(({ offset, opacity }) => <stop key={offset} offset={offset} stopColor="white" stopOpacity={opacity} />)}
    </linearGradient>
  </>;
});

export const FrostDefinitions = memo(function FrostDefinitions() {
  return <>
    <filter id="curve-opacity-warp" filterUnits="userSpaceOnUse" x="40" y="16" width="420" height="104" colorInterpolationFilters="sRGB">
      <feTurbulence type="fractalNoise" baseFrequency="0.012 0.025" numOctaves="1" seed="7" result="warp" />
      <feDisplacementMap in="SourceGraphic" in2="warp" scale="6" xChannelSelector="R" yChannelSelector="G" />
    </filter>
    <mask id="curve-fade" maskUnits="userSpaceOnUse" x="40" y="16" width="420" height="104" style={{ maskType: 'alpha' }}>
      {/* Overscan keeps displacement from pulling transparent edges into the plot. */}
      <rect x="32" y="8" width="436" height="120" fill="url(#curve-opacity)" filter="url(#curve-opacity-warp)" />
    </mask>
    <radialGradient id="ambient-frost-light" gradientUnits="userSpaceOnUse" cx="0" cy="0" r="1" gradientTransform="translate(14 -26) scale(450 290)">
      {ambientFalloff.map(({ radius, alpha }) => <stop key={radius} offset={radius} stopColor="white" stopOpacity={alpha} />)}
    </radialGradient>
    <mask id="ambient-frost-mask" maskUnits="userSpaceOnUse" x="0" y="0" width="476" height="152" style={{ maskType: 'alpha' }}>
      <rect width="476" height="152" rx="14" fill="url(#ambient-frost-light)" />
    </mask>
    {[false, true].flatMap(ambient => [false, true].map(dark => <filter key={`${ambient}-${dark}`} id={`${ambient ? 'ambient' : 'curve'}-frost${dark ? '-dark' : ''}`} filterUnits="userSpaceOnUse" x={ambient ? 0 : 40} y={ambient ? 0 : 16} width={ambient ? 476 : 420} height={ambient ? 152 : 104} colorInterpolationFilters="sRGB">
      <feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves="3" seed="12" stitchTiles="stitch" />
      <feColorMatrix type="saturate" values="0" />
      <feComponentTransfer result="grain">
        <feFuncR type="linear" slope="3" intercept="-1" />
        <feFuncG type="linear" slope="3" intercept="-1" />
        <feFuncB type="linear" slope="3" intercept="-1" />
        <feFuncA type="linear" slope="0" intercept="1" />
      </feComponentTransfer>
      {dark
        ? <feComposite in="SourceGraphic" in2="grain" operator="arithmetic" k1="0" k2="1" k3="0.45" k4="-0.18" />
        : <feBlend in2="SourceGraphic" mode="soft-light" />}
      <feComposite in2="SourceGraphic" operator="in" />
    </filter>))}
  </>;
});

export const AmbientFrost = memo(function AmbientFrost() {
  return <>
    <g className="ambient-frost" pointerEvents="none" aria-hidden="true">
      {[false, true].map(dark => <rect key={String(dark)} className={dark ? 'frost-dark' : 'frost-light'} width="476" height="152" rx="14" fill="var(--surface)" mask="url(#ambient-frost-mask)" filter={`url(#ambient-frost${dark ? '-dark' : ''})`} />)}
    </g>
  </>;
});

export const GraphGrid = memo(function GraphGrid() {
  return <>
    {[0, 6, 12, 18, 24].map(hour => <g key={hour}>
      <line className="grid" x1={x(hour * 60)} x2={x(hour * 60)} y1="16" y2="120" />
      {hour === 24
        ? <g aria-label="24:00" role="img" pointerEvents="none">{endTimeBlurLevels.map((blur, layer) => <g key={layer} mask={`url(#end-time-${layer}-mask)`} aria-hidden="true">
            <text x="460" y="142" textAnchor="middle" filter={blur > 0 ? `url(#end-time-${layer}-blur)` : undefined}>24:00</text>
          </g>)}</g>
        : <text x={x(hour * 60)} y="142" textAnchor="middle">{String(hour).padStart(2, '0')}:00</text>}
    </g>)}
    {[0, 0.5, 1].map(value => <g key={value}><line className="grid" x1="40" x2="460" y1={y(value)} y2={y(value)} /><text x="7" y={y(value) + 4}>{value * 100}</text></g>)}
  </>;
});

