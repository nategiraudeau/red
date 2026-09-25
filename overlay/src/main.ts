import './style.scss';
import { OVERLAY_COLOR, OVERLAY_SPEED_MULTIPLIER, RIPPLE_COLORS } from './config';
import { CELL_WIDTH, CELL_HEIGHT, createCellPainter } from './terminal';
import { AsciiGrid } from './ascii-grid';
import { composeOverlay } from './content';
import { RIPPLE_FPS, RIPPLE_DURATION_MS } from './ripple';
import { RippleTrail, RIPPLE_TOTAL_DURATION_MS } from './ripple-trail';
import { HANDOFF_LEAD_MS, FILTER_SETTLE_MS, sweepTimeline } from './sweep-timeline';

if (!Number.isFinite(OVERLAY_SPEED_MULTIPLIER) || OVERLAY_SPEED_MULTIPLIER <= 0) {
  throw new Error('Overlay speed multiplier must be a positive finite number');
}

const root = document.querySelector<HTMLDivElement>('#root');
if (!root) throw new Error('Overlay root is missing');

const grid = document.createElement('canvas');
grid.className = 'grid';
grid.setAttribute('aria-hidden', 'true');
root.replaceChildren(grid);
const context = grid.getContext('2d');
if (!context) throw new Error('Overlay canvas is unavailable');

let rippleStart: number | null = null;
let trail: RippleTrail | null = null;
let runeSeed = 0;
let frameTimer = 0;
let finishTimer = 0;
let handoffTimer = 0;
let sweepStart: number | null = null;
let sweepToken: string | null = null;
let nativeFrames = false;
let filterReady: (() => void) | null = null;
function releaseFilter(): void {
  const ready = filterReady;
  filterReady = null;
  sweepToken = null;
  sweepStart = null;
  ready?.();
}
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');

let surface: AsciiGrid | null = null;
let staticCells: { character: string; column: number; row: number }[] = [];

function render(): void {
  clearTimeout(frameTimer);
  frameTimer = 0;
  const scale = window.devicePixelRatio || 1;
  const width = Math.ceil(window.innerWidth * scale);
  const height = Math.ceil(window.innerHeight * scale);
  // Resizing resets the backing store and drawing state, even at the same size.
  if (grid.width !== width) grid.width = width;
  if (grid.height !== height) grid.height = height;
  context!.clearRect(0, 0, width, height);
  const columns = Math.floor(window.innerWidth / CELL_WIDTH);
  const rows = Math.floor(window.innerHeight / CELL_HEIGHT);
  if (!surface || surface.columns !== columns || surface.rows !== rows) {
    surface = new AsciiGrid(columns, rows);
    composeOverlay(surface);
    staticCells = [];
    surface.forEachCell((character, column, row) => staticCells.push({ character, column, row }));
  }
  const paint = createCellPainter(context!, scale);
  // Keep the original direct glyph painting and compositing order.
  context!.fillStyle = OVERLAY_COLOR;
  for (const { character, column, row } of staticCells) {
    paint(character, column, row);
  }
  const now = performance.now();
  if (sweepStart !== null && sweepToken && !reducedMotion.matches) {
    const frame = sweepTimeline(now - sweepStart, window.innerWidth, window.innerHeight, OVERLAY_SPEED_MULTIPLIER);
    const host = (window as Window & { webkit?: { messageHandlers?: { redSweep?: { postMessage(value: unknown): void } } } }).webkit;
    host?.messageHandlers?.redSweep?.postMessage({ token: sweepToken, ...frame });
    if (frame.finished) releaseFilter();
  }
  if (reducedMotion.matches) releaseFilter();
  if (rippleStart !== null) {
    const elapsed = (now - rippleStart) * OVERLAY_SPEED_MULTIPLIER;
    if (elapsed >= RIPPLE_TOTAL_DURATION_MS || reducedMotion.matches) { rippleStart = null; trail = null; }
    else {
      if (!trail || trail.columns !== surface.columns || trail.rows !== surface.rows) {
        trail = new RippleTrail(surface.columns, surface.rows, runeSeed);
      }
      trail.sample(elapsed, (character, column, row, alpha) => {
        context!.globalAlpha = alpha;
        // Warm the dimmer tail as it fades away from the red crest.
        context!.fillStyle = RIPPLE_COLORS[Math.round(Math.max(0, Math.min(1, alpha / 0.75)) * 255)];
        paint(character, column, row);
      });
      context!.globalAlpha = 1;
      // Schedule from the start clock to avoid drift after late callbacks.
      const nextDeadline = rippleStart + (Math.floor(elapsed * RIPPLE_FPS / 1000) + 1) * 1000 / RIPPLE_FPS / OVERLAY_SPEED_MULTIPLIER;
      if (!nativeFrames) frameTimer = window.setTimeout(render, Math.max(1, nextDeadline - performance.now()));
    }
  }
  grid.dataset.effect = rippleStart === null ? 'idle' : 'ripple';
  grid.dataset.columns = String(surface.columns);
  grid.dataset.rows = String(surface.rows);
  grid.dataset.ready = 'true';
}

// The native compositor consumes the exact same clock and geometry as the ASCII.
window.addEventListener('red:channel-state', (event: Event) => {
  const detail = (event as CustomEvent<{ enabled: boolean; animate: boolean; ready?: () => void; token?: string; startAt?: number; nativeFrames?: boolean }>).detail;
  if (!detail || typeof detail.enabled !== 'boolean') return;
  releaseFilter();
  filterReady = detail.ready ?? null;
  sweepToken = detail.token ?? null;
  nativeFrames = detail.nativeFrames === true && sweepToken !== null;
  clearTimeout(finishTimer);
  clearTimeout(handoffTimer);
  trail = null;
  const delay = (detail.startAt ?? Date.now()) - Date.now();
  rippleStart = detail.enabled && detail.animate && !reducedMotion.matches ? performance.now() + delay : null;
  sweepStart = rippleStart;
  if (rippleStart !== null) {
    runeSeed = Math.floor(Math.random() * 0x100000000);
    // Explicit completion also clears the final frame if WebKit throttles updates.
    handoffTimer = window.setTimeout(render, delay + Math.max(0, RIPPLE_DURATION_MS / OVERLAY_SPEED_MULTIPLIER - HANDOFF_LEAD_MS));
    const finishDelay = Math.max(
      RIPPLE_TOTAL_DURATION_MS / OVERLAY_SPEED_MULTIPLIER,
      RIPPLE_DURATION_MS / OVERLAY_SPEED_MULTIPLIER + FILTER_SETTLE_MS + 20,
    );
    finishTimer = window.setTimeout(() => {
      render();
      releaseFilter();
      rippleStart = null;
      trail = null;
      render();
    }, delay + finishDelay);
  }
  if (rippleStart === null) releaseFilter();
  render();
});
// Token checks discard stale native ticks after cancellation or a new sweep.
window.addEventListener('red:animation-frame', (event: Event) => {
  if (nativeFrames && sweepToken && (event as CustomEvent<string>).detail === sweepToken) render();
});
reducedMotion.addEventListener('change', render);
window.addEventListener('pagehide', () => { clearTimeout(frameTimer); clearTimeout(finishTimer); clearTimeout(handoffTimer); releaseFilter(); });
new ResizeObserver(render).observe(root);
window.addEventListener('resize', render);
render();
