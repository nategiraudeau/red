import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { createPortal } from 'react-dom';
import { parseFalloff, channelGain, falloffRail, falloffPosition, projectFalloff, clamp, type Falloff, addPoint, curveSorted, editPoint, movePoint, sorted, time, type Point } from './curve';
import './style.scss';
import { readPalette, paletteFrames } from './theme-transition';
import { Icon } from './icons';
import { DragRing, AnimatedIcon, AnimatedText } from './animated-controls';
import { ThemePicker, type Theme } from './theme-picker';
import { x, y, curvePath, ambientGlow, EndTimeDefinitions, CurveFillGradient, CurveOpacityGradient, FrostDefinitions, AmbientFrost, GraphGrid } from './graph';

import type { Action, BridgeMessage, Snapshot } from './bridge';
import { createDevBridge } from './dev-bridge';

declare const __RED_DEV__: boolean;
const devBridge = __RED_DEV__ && !window.webkit?.messageHandlers?.red ? createDevBridge() : null;
declare global {
  interface Window {
    redInitialTheme?: 'auto' | 'light' | 'dark';
    redReceive?: (state: Snapshot) => void;
    webkit?: { messageHandlers: { red: { postMessage: (message: BridgeMessage) => Promise<Snapshot> } } };
  }
}

function FalloffInput({ channel, value, disabled, save, report }: { channel: keyof Falloff; value: number; disabled: boolean; save: (value: number) => void; report: (message: string) => void }) {
  const [text, setText] = useState<string | null>(null);
  const draft = useRef<string | null>(null);
  function finish(cancel = false) {
    const current = draft.current;
    draft.current = null; setText(null);
    if (cancel || current === null) return;
    try { const next = parseFalloff(current); if (next !== value) save(next); }
    catch (error) { report((error as Error).message); }
  }
  return <label className={`falloff-value ${channel}`} title="Half-output intensity (0–1). Zero suppresses this channel whenever filtering is active.">
    <span>{channel === 'green' ? 'G' : 'B'}</span>
    <input aria-label={`${channel} falloff value`} inputMode="decimal" placeholder="0.5" disabled={disabled} value={text ?? String(value)}
      onChange={event => { draft.current = event.target.value; setText(event.target.value); }}
      onBlur={() => finish()}
      onKeyDown={event => { if (event.key === 'Enter' || event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); finish(event.key === 'Escape'); event.currentTarget.blur(); } }} />
  </label>;
}

function App() {
  const [themeOpen, setThemeOpen] = useState(false);
  const [awaitingThemeMessage, setAwaitingThemeMessage] = useState(false);
  const themePicker = useRef<HTMLDivElement>(null);
  const themeToggle = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!themeOpen) return;
    const dismiss = (event: MouseEvent) => {
      if (event.target instanceof Node && !themePicker.current?.contains(event.target)) setThemeOpen(false);
    };
    document.addEventListener('click', dismiss);
    return () => document.removeEventListener('click', dismiss);
  }, [themeOpen]);
  const [theme, setTheme] = useState<Theme>(() => {
    if (window.redInitialTheme) return window.redInitialTheme;
    try {
      const saved = localStorage.getItem('red-theme');
      if (saved === 'light' || saved === 'dark') return saved;
    } catch { /* Storage may be unavailable in the native webview. */ }
    return 'auto';
  });
  const themeWave = useRef<HTMLDivElement>(null);
  const themeWaveAnimation = useRef<Animation | null>(null);
  const themeBlur = useRef<HTMLDivElement>(null);
  const themeBlurAnimation = useRef<Animation | null>(null);
  const paletteAnimation = useRef<Animation | null>(null);
  useLayoutEffect(() => {
    const system = matchMedia('(prefers-color-scheme: dark)');
    let nativeFrame = 0;
    let nativeDelay: number | undefined;
    const syncNativeTheme = () => {
      void window.webkit?.messageHandlers?.red.postMessage({ action: 'theme', value: theme })
        .catch(error => console.error('Could not update window appearance:', error));
    };
    const applyTheme = () => {
      const root = document.documentElement;
      const next = theme === 'auto' ? (system.matches ? 'dark' : 'light') : theme;
      if (root.dataset.theme === next) { syncNativeTheme(); return; }
      cancelAnimationFrame(nativeFrame);
      window.clearTimeout(nativeDelay);
      const animate = !!root.dataset.theme && !matchMedia('(prefers-reduced-motion: reduce)').matches;
      const from = animate ? readPalette(root) : null;
      paletteAnimation.current?.cancel();
      root.classList.toggle('theme-changing', animate);
      root.dataset.theme = next;
      if (animate) {
        const animation = root.animate(paletteFrames(from!, readPalette(root)), {
          duration: 800, easing: 'cubic-bezier(.22, .61, .36, 1)',
        });
        paletteAnimation.current = animation;
        animation.onfinish = () => {
          if (paletteAnimation.current === animation) root.classList.remove('theme-changing');
        };
      }
      themeWaveAnimation.current?.cancel();
      themeBlurAnimation.current?.cancel();
      if (animate && themeWave.current) {
        themeWaveAnimation.current = themeWave.current.animate([
          { transform: 'translateY(0)', visibility: 'visible' },
          { transform: 'translateY(-390vh)', visibility: 'visible' },
        ], { duration: 800, easing: 'cubic-bezier(0.74, 0.44, 0, 1)' });
        const wave = themeWaveAnimation.current;
        // Sync when the mask’s leading edge reaches the top of the viewport.
        const syncAtTop = () => {
          const progress = wave.effect?.getComputedTiming().progress;
          if ((progress !== null && progress !== undefined && progress >= .2 * 4.9 / 3.9) || wave.playState === 'finished') {
            nativeDelay = window.setTimeout(syncNativeTheme, 50);
          } else nativeFrame = requestAnimationFrame(syncAtTop);
        };
        if (window.webkit?.messageHandlers?.red) nativeFrame = requestAnimationFrame(syncAtTop);
      }
      if (!animate || !themeWave.current) syncNativeTheme();
      if (animate && themeBlur.current) {
        themeBlurAnimation.current = themeBlur.current.animate([
          { transform: 'translateY(0)', visibility: 'visible', offset: 0, easing: 'cubic-bezier(0.74, 0.44, 0, 1)' },
          { transform: 'translateY(-156.25vh)', visibility: 'visible', offset: 0.5882352941, easing: 'ease-out' },
          { transform: 'translateY(-190vh)', visibility: 'visible', offset: 1 },
        ], { duration: 1700, easing: 'linear' });
      }
    };
    applyTheme();
    system.addEventListener('change', applyTheme);
    try { localStorage.setItem('red-theme', theme); } catch { /* Keep the override for this session. */ }
    return () => {
      cancelAnimationFrame(nativeFrame);
      window.clearTimeout(nativeDelay);
      system.removeEventListener('change', applyTheme);
    };
  }, [theme]);
  useEffect(() => () => {
    paletteAnimation.current?.cancel();
    themeWaveAnimation.current?.cancel();
    themeBlurAnimation.current?.cancel();
    document.documentElement.classList.remove('theme-changing');
  }, []);
  const [glowVariation] = useState(() => ({
    '--echo-angle': `${155 + Math.random() * 50}deg`,
    '--echo-period': `${10 + Math.random() * 4}s`,
  } as React.CSSProperties));
  const [state, setState] = useState<Snapshot | null>(null);
  const effectEnabled = !!state && !state.settings.paused;
  const [effectVisible, setEffectVisible] = useState(false);
  const effectLayer = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    const layer = effectLayer.current;
    if (!layer) return;
    if (effectEnabled) setEffectVisible(true);
    // Retarget the displayed opacity so interrupted entrances never flash to full strength.
    const from = getComputedStyle(layer).opacity;
    const to = effectEnabled ? '1' : '0';
    const fade = layer.animate([{ opacity: from }, { opacity: to }], {
      duration: 200, easing: 'ease-out', fill: 'forwards',
    });
    fade.onfinish = () => {
      layer.style.opacity = to;
      fade.cancel();
      if (!effectEnabled) setEffectVisible(false);
    };
    return () => {
      layer.style.opacity = getComputedStyle(layer).opacity;
      fade.onfinish = null;
      fade.cancel();
    };
  }, [effectEnabled]);
  const [draft, setDraft] = useState<Point[] | null>(null);
  const [falloffDraft, setFalloffDraft] = useState<Falloff | null>(null);
  const channelDrag = useRef<{ channel: keyof Falloff; value: Falloff; rail: [Point, Point]; offsetX: number; offsetY: number } | null>(null);
  const [maximum, setMaximum] = useState<number | null>(null);
  const [sweepEnabled, setSweepEnabled] = useState(false);
  const [selected, setSelected] = useState<number | null>(null);
  const [draggingPoint, setDraggingPoint] = useState<number | null>(null);
  const [tableActive, setTableActive] = useState(false);
  const tableRegion = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const updateTableActive = (event: PointerEvent) => {
      if (!(event.target instanceof Node) || !tableRegion.current?.contains(event.target)) {
        setTableActive(false);
        // Let the remove button consume the selection before clearing it.
        if (!(event.target instanceof Element) || !event.target.closest('button.remove, .point')) setSelected(null);
      }
    };
    document.addEventListener('pointerdown', updateTableActive, true);
    return () => document.removeEventListener('pointerdown', updateTableActive, true);
  }, []);
  const [editing, setEditing] = useState<{ index: number; field: 'minute' | 'intensity'; text: string } | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const stateRef = useRef<Snapshot | null>(null);
  const drag = useRef<{ index: number; points: Point[]; frame: number; target: SVGCircleElement } | null>(null);
  const svg = useRef<SVGSVGElement>(null);
  const editingRef = useRef(editing);
  const requestPending = useRef(false);
  const apply = (next: Snapshot) => { stateRef.current = next; setState(next); };
  async function send(action: Action, value?: unknown) {
    const bridge = window.webkit?.messageHandlers?.red ?? devBridge;
    if (!bridge) throw new Error('The editor must be opened in Red.');
    const next = await bridge.postMessage({ action, value });
    apply(next);
    return next;
  }
  async function act(action: Action, value?: unknown) {
    if (requestPending.current) return;
    if (themeOpen) { setAwaitingThemeMessage(true); setThemeOpen(false); }
    if (action === 'toggle') setSweepEnabled(true);
    requestPending.current = true; setBusy(true); setError('');
    try { await send(action, value); } catch (e) { setError((e as Error).message); }
    finally { requestPending.current = false; setBusy(false); setAwaitingThemeMessage(false); }
  }
  async function savePoints(points: Point[]) {
    setDraft(points);
    await act('points', points);
    setDraft(null);
  }
  useEffect(() => {
    window.redReceive = apply;
    const stopDev = devBridge?.start(apply);
    send('ready').catch(e => setError(e.message));
    return () => { stopDev?.(); delete window.redReceive; if (drag.current) cancelAnimationFrame(drag.current.frame); };
  }, []);
  const canPresent = !!state || !!error;
  useEffect(() => {
    if (!canPresent) return;
    // Paint the initial theme and content before revealing the native webview.
    let frame = requestAnimationFrame(() => {
      frame = requestAnimationFrame(() => {
        void window.webkit?.messageHandlers?.red.postMessage({ action: 'presented' }).catch(() => {});
      });
    });
    return () => cancelAnimationFrame(frame);
  }, [canPresent]);
  function startEdit(index: number, field: 'minute' | 'intensity') {
    if (disabled) return;
    const point = points[index];
    const edit = {
      index,
      field,
      text: field === 'minute' ? time(point.minute) : String(Math.round(point.intensity * 100)),
    };
    editingRef.current = edit;
    setEditing(edit);
  }
  function finishEdit(cancel = false) {
    const edit = editingRef.current;
    if (!edit) return;
    editingRef.current = null; setEditing(null);
    if (cancel || !stateRef.current) return;
    try {
      const original = stateRef.current.settings.points;
      const next = editPoint(original, edit.index, edit.field, edit.text);
      setSelected(null);
      if (JSON.stringify(original) !== JSON.stringify(next)) void savePoints(next);
    } catch (e) { setError((e as Error).message); }
  }
  function endDrag(cancel: boolean) {
    const current = drag.current;
    if (!current) return;
    cancelAnimationFrame(current.frame); drag.current = null;
    setDraggingPoint(null);
    if (cancel) setDraft(null);
    else { setSelected(current.points[current.index].minute); void savePoints(sorted(current.points)); }
  }
  function endChannelDrag(cancel: boolean) {
    const current = channelDrag.current;
    if (!current) return;
    channelDrag.current = null;
    if (cancel) setFalloffDraft(null);
    else void act('falloff', current.value).then(() => setFalloffDraft(null));
  }
  const points = draft ?? state?.settings.points ?? [];
  const scale = maximum ?? state?.settings.maximum ?? 1;
  // Follow half the full-height curve's drop as the intensity slider is lowered.
  const gradientShift = (1 - scale) * 104 / 2;
  // During preview, the bridge's minute tracks playback rather than the clock.
  const now = new Date();
  const currentMinute = state?.preview
    ? now.getHours() * 60 + now.getMinutes() + now.getSeconds() / 60
    : state?.minute ?? 0;
  const falloff = falloffDraft ?? state?.settings.falloff ?? { green: .5, blue: .5 };
  // Native snapshots replace point arrays even when only the clock changes.
  const pointsKey = JSON.stringify(points);
  const geometry = useMemo(() => {
    const ordered = sorted(points);
    const midnight = curveSorted(ordered, 0);
    // Share time samples between the channel lines and fill so their gains stay aligned.
    const samples = [...new Set([...Array.from({ length: 421 }, (_, i) => i / 420 * 1440), ...ordered.map(p => p.minute)])]
      .sort((a, b) => a - b).map(minute => ({ minute, intensity: curveSorted(ordered, minute) }));
    return { ordered, midnight, samples, rail: falloffRail(ordered), basePath: curvePath(ordered, midnight, 1) };
  }, [pointsKey]);
  const rail = geometry.rail;
  const scaledPath = useMemo(() => curvePath(geometry.ordered, geometry.midnight, scale), [geometry, scale]);
  const gainSamples = useMemo(() => geometry.samples.map(({ minute, intensity }) => ({
    minute, green: channelGain(intensity * scale, falloff.green), blue: channelGain(intensity * scale, falloff.blue),
  })), [geometry, scale, falloff.green, falloff.blue]);
  const channelPaths = useMemo(() => {
    const path = (channel: keyof Falloff) => gainSamples.map((sample, i) =>
      `${i ? 'L' : 'M'}${x(sample.minute)} ${y(1 - sample[channel])}`
    ).join(' ');
    return { green: path('green'), blue: path('blue') };
  }, [gainSamples]);
  const message = error || state?.message || '';
  const [lastMessage, setLastMessage] = useState(message);
  if (message !== lastMessage) {
    setLastMessage(message);
    if (themeOpen) setThemeOpen(false);
  }
  const disabled = !state || busy;
  // Mount controls with real initial values, rather than animating placeholder changes.
  if (!canPresent) return null;
  return <main className={state || error ? 'ready' : undefined} aria-label="Red" data-enabled={!!state && !state.settings.paused} onKeyDown={event => { if (event.key === 'Escape') { endDrag(true); endChannelDrag(true); } }}>
    {createPortal(<div className="theme-wave-layer" aria-hidden="true"><div className="theme-wave-blur" ref={themeBlur} /><div className="theme-wave-color" ref={themeWave} /></div>, document.body)}
    <div className="ambient-glow" aria-hidden="true" style={{ backgroundImage: ambientGlow }} />
    <div className="toolbar">
      <button className="toggle icon" aria-pressed={!!state && !state.settings.paused} title={state?.settings.paused ? 'Resume' : 'Pause'} aria-label={state?.settings.paused ? 'Resume' : 'Pause'} disabled={disabled} onClick={() => void act('toggle')}><Icon name="red-sunset" />{(effectEnabled || effectVisible) && <span ref={effectLayer} className="toggle-effects" aria-hidden="true"><span className="toggle-glimmer" aria-hidden="true"><span><i><b /></i></span></span><span className="toggle-glimmer glow-echo" style={glowVariation} aria-hidden="true"><span><i><b /></i></span></span></span>}</button>
      <input className={`maximum${state?.settings.paused ? ' paused' : ''}`} style={{ '--range-fill': `${Math.round(scale * 100)}%` } as React.CSSProperties} type="range" min="0" max="100" step="1" value={Math.round(scale * 100)} aria-label="Intensity" title="Intensity" disabled={disabled}
        onChange={e => setMaximum(Number(e.target.value) / 100)}
        onPointerUp={e => { const value = Number(e.currentTarget.value) / 100; void act('maximum', value).then(() => setMaximum(null)); }}
        onPointerCancel={() => setMaximum(null)}
        onKeyUp={e => { if (['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Home', 'End', 'PageUp', 'PageDown'].includes(e.key)) void act('maximum', Number(e.currentTarget.value) / 100).then(() => setMaximum(null)); }} />
      <span className="maximum-sweep" data-active={sweepEnabled && !!state && !state.settings.paused} aria-hidden="true" style={{ width: 120 * scale }}><i /></span>
      <span className="maximum-label">{Math.round(scale * 100)}%</span>
      <button className="preview icon rounded-left" title={state?.preview ? 'Stop preview' : 'Preview day'} aria-label={state?.preview ? 'Stop preview' : 'Preview day'} disabled={disabled} onClick={() => void act('preview')}><AnimatedIcon name={state?.preview ? 'stop' : 'eye'} /></button>
      <button className="shortcut rounded-right" title={state?.recording ? 'Cancel recording' : 'Shortcut'} aria-label={state?.recording ? 'Cancel recording' : 'Shortcut'} disabled={disabled} onClick={() => void act('shortcut')}><AnimatedText className="shortcut-label" text={state?.shortcutText ?? ''} icon={state?.recording ? 'record' : 'keyboard'} tone={state?.recording ? 'recording' : ''} /></button>
    </div>
    <svg ref={svg} className="graph" viewBox="0 0 476 152" aria-label="Daily curve" role="group">
      <title>Daily curve</title>
      <defs>
        <EndTimeDefinitions />
        <CurveFillGradient samples={gainSamples} />
        <CurveOpacityGradient shift={gradientShift} />
        <FrostDefinitions />
      </defs>
      <AmbientFrost />
      <g className="curve-fill" pointerEvents="none" aria-hidden="true">
        {[false, true].map(dark => <path key={String(dark)} className={dark ? 'frost-dark' : 'frost-light'} d={`${scaledPath} L460 120 L40 120 Z`} fill="url(#curve-fill)" mask="url(#curve-fade)" filter={`url(#curve-frost${dark ? '-dark' : ''})`} />)}
      </g>
      <GraphGrid />
      <path className="base-curve" d={geometry.basePath} />
      {(['green', 'blue'] as const).map(channel => <path key={channel} className={`channel-curve ${channel}`} d={channelPaths[channel]} />)}
      <path className="scaled-curve" d={scaledPath} />
      {state && <line className="now" aria-label="Current time" x1={x(currentMinute)} x2={x(currentMinute)} y1="16" y2="120" />}
      {state?.preview && <line className="now preview-playhead" aria-label={`Preview time ${time(Math.floor(state.minute))}`} x1={x(state.minute)} x2={x(state.minute)} y1="16" y2="120" />}
      {points.map((p, index) => <g key={`ring-${index}`} transform={`translate(${x(p.minute)} ${y(p.intensity)})`} aria-hidden="true" pointerEvents="none">
        <DragRing active={draggingPoint === index} />
      </g>)}
      {points.map((p, index) => <circle key={index} className={`point ${selected === p.minute || draggingPoint === index ? 'selected' : ''}`} cx={x(p.minute)} cy={y(p.intensity)} r="4" tabIndex={disabled ? -1 : 0} role="button" aria-label={`${time(p.minute)}, ${Math.round(p.intensity * 100)}%`}
        onPointerDown={e => {
          if (disabled || channelDrag.current || e.button !== 0) return;
          e.preventDefault(); e.currentTarget.focus(); e.currentTarget.setPointerCapture(e.pointerId);
          drag.current = { index, points: [...points], frame: 0, target: e.currentTarget }; setDraggingPoint(index); setSelected(p.minute); setError('');
        }}
        onPointerMove={e => {
          const current = drag.current; if (!current || !svg.current || current.target !== e.currentTarget) return;
          const bounds = svg.current.getBoundingClientRect();
          current.points = movePoint(current.points, current.index, ((e.clientX - bounds.left) * 476 / bounds.width - 40) / 420 * 1440, (120 - (e.clientY - bounds.top) * 152 / bounds.height) / 104);
          cancelAnimationFrame(current.frame);
          current.frame = requestAnimationFrame(() => setDraft([...current.points]));
        }}
        onPointerUp={() => endDrag(false)} onPointerCancel={() => endDrag(true)} onLostPointerCapture={() => endDrag(true)}
        onKeyDown={e => {
          if (disabled || !['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(e.key)) return;
          e.preventDefault(); const next = movePoint(points, index, p.minute + (e.key === 'ArrowLeft' ? -5 : e.key === 'ArrowRight' ? 5 : 0), p.intensity + (e.key === 'ArrowUp' ? 0.01 : e.key === 'ArrowDown' ? -0.01 : 0));
          setSelected(next[index].minute); void savePoints(sorted(next));
        }} />)}
      {(['green', 'blue'] as const).map(channel => {
        const anchor = falloffPosition(rail, falloff[channel]);
        const offset = channel === 'green' ? -14 : 14;
        const labelY = y(anchor.intensity) + (anchor.intensity > .65 ? 24 : -24);
        const labelX = clamp(x(anchor.minute) + offset, 24, 452);
        return <g key={channel} className={`channel-handle ${channel}`} tabIndex={disabled ? -1 : 0} role="slider"
          aria-label={`${channel} falloff`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(falloff[channel] * 100)} aria-valuetext={`Half output at ${Math.round(falloff[channel] * 100)}% intensity`}
          onPointerDown={e => {
            if (disabled || drag.current || channelDrag.current || e.button !== 0 || !svg.current) return;
            e.preventDefault(); e.currentTarget.focus(); e.currentTarget.setPointerCapture(e.pointerId);
            const bounds = svg.current.getBoundingClientRect();
            channelDrag.current = { channel, value: { ...falloff }, rail, offsetX: (e.clientX - bounds.left) * 476 / bounds.width - x(anchor.minute), offsetY: (e.clientY - bounds.top) * 152 / bounds.height - y(anchor.intensity) };
          }}
          onPointerMove={e => {
            const current = channelDrag.current;
            if (!current || current.channel !== channel || !svg.current) return;
            const bounds = svg.current.getBoundingClientRect();
            const value = projectFalloff(current.rail, ((e.clientX - bounds.left) * 476 / bounds.width - current.offsetX - 40) / 420 * 1440, (120 - (e.clientY - bounds.top) * 152 / bounds.height + current.offsetY) / 104);
            current.value = { ...current.value, [channel]: value }; setFalloffDraft(current.value);
          }}
          onPointerUp={() => endChannelDrag(false)} onPointerCancel={() => endChannelDrag(true)} onLostPointerCapture={() => endChannelDrag(true)}
          onKeyDown={e => {
            if (disabled || !['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Home', 'End'].includes(e.key)) return;
            e.preventDefault();
            const value = e.key === 'Home' ? 0 : e.key === 'End' ? 1 : clamp(falloff[channel] + (['ArrowRight', 'ArrowUp'].includes(e.key) ? .01 : -.01), 0, 1);
            void act('falloff', { ...falloff, [channel]: Math.round(value * 100) / 100 });
          }}>
          <title>{`${channel === 'green' ? 'Green' : 'Blue'}: half output at ${Math.round(falloff[channel] * 100)}% intensity. Drag along the curve; lower is faster. Arrow keys adjust by 1%.`}</title>
          <line x1={x(anchor.minute)} y1={y(anchor.intensity)} x2={labelX} y2={labelY} />
          <circle cx={x(anchor.minute)} cy={y(anchor.intensity)} r={channel === 'green' ? 4 : 2} />
          <foreignObject x={labelX - 10} y={labelY - 10} width="20" height="20" pointerEvents="none" aria-hidden="true">
            <div className="channel-handle-backdrop">{channel === 'green' ? 'G' : 'B'}</div>
          </foreignObject>
          <rect x={labelX - 10} y={labelY - 10} width="20" height="20" rx="5" />
        </g>;
      })}
    </svg>
    <div className="falloff-hint"><span>Drag G / B along the curve</span>
      {(['green', 'blue'] as const).map(channel => <FalloffInput key={channel} channel={channel} value={falloff[channel]} disabled={disabled}
        save={value => void act('falloff', { ...(stateRef.current?.settings.falloff ?? falloff), [channel]: value })} report={setError} />)}
    </div>
    <div className="table-scroll" ref={tableRegion} onBlur={event => { if (!event.currentTarget.contains(event.relatedTarget)) setTableActive(false); }}><table aria-label="Curve points"><tbody>
      {points.map((p, index) => <tr key={index} className={tableActive && selected === p.minute ? 'selected' : ''}
        onPointerDown={() => { setSelected(p.minute); setTableActive(true); }}
        onFocus={() => { setSelected(p.minute); setTableActive(true); }}>
        {(['minute', 'intensity'] as const).map(field => <td key={field} tabIndex={disabled ? -1 : 0} aria-label={field === 'minute' ? 'Time' : 'Intensity'}
          onDoubleClick={() => startEdit(index, field)}
          onKeyDown={e => { if (e.key === 'Enter' && !editing) startEdit(index, field); }}>
          {editing?.index === index && editing.field === field ? <input autoFocus aria-label={field === 'minute' ? 'Time' : 'Intensity'} value={editing.text} onFocus={e => e.currentTarget.select()} onChange={e => { const next = { ...editing, text: e.target.value }; editingRef.current = next; setEditing(next); }} onBlur={() => finishEdit()} onKeyDown={e => { if (e.key === 'Enter' || e.key === 'Escape') { e.stopPropagation(); e.preventDefault(); finishEdit(e.key === 'Escape'); } }} /> : field === 'minute' ? time(p.minute) : `${Math.round(p.intensity * 100)}%`}
        </td>)}
      </tr>)}
    </tbody></table></div>
    <footer data-theme-open={themeOpen}>
      <div className="point-actions">
      <button className="add icon rounded-left" title="Add point" aria-label="Add point" disabled={disabled} onClick={() => { try { const next = addPoint(points); setSelected(next.find(p => !points.some(old => old.minute === p.minute))!.minute); void savePoints(next); } catch (e) { setError((e as Error).message); } }}><Icon name="plus" /></button>
      <button className="remove icon rounded-right" title="Remove point" aria-label="Remove point" disabled={disabled} onClick={() => { if (selected === null || !points.some(p => p.minute === selected)) setError('Select a point to remove.'); else if (points.length <= 1) setError('Keep at least one point. A single point is a constant filter.'); else { void savePoints(points.filter(p => p.minute !== selected)); setSelected(null); } }}><Icon name="minus" /></button>
      </div>
      <ThemePicker theme={theme} themeOpen={themeOpen} setTheme={setTheme} setThemeOpen={setThemeOpen} themePicker={themePicker} themeToggle={themeToggle} />
      <AnimatedText className="message" concealed={themeOpen || awaitingThemeMessage} text={message} tone={state?.recording && !error ? 'hint' : ''} />
      <button className="quit" title="Quit" onClick={() => void act('quit')} disabled={disabled}>Quit</button>
      <button className="done" title="Done" onClick={() => void act('done')} disabled={disabled}>Done<Icon name="check" /></button>
    </footer>
  </main>;
}
createRoot(document.getElementById('root')!).render(<App />);
