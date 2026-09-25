import type { BridgeMessage, Snapshot } from './bridge';
import type { Falloff, Point } from './curve';

const devMessage = 'Dev mode · mock settings';
const currentMinute = () => {
  const now = new Date();
  return now.getHours() * 60 + now.getMinutes() + now.getSeconds() / 60;
};

// Browser-only state. Never reads or writes the native app's settings.
export function createDevBridge() {
  const state: Snapshot = {
    settings: {
      version: 1, paused: true, maximum: 1, falloff: { green: .5, blue: .5 },
      points: [{ minute: 0, intensity: 1 }, { minute: 360, intensity: 1 },
        { minute: 480, intensity: 0 }, { minute: 1080, intensity: 0 }, { minute: 1320, intensity: 1 }],
      shortcut: { keyCode: 15, modifiers: 0, label: '⌃⌥⇧⌘R' },
    },
    minute: currentMinute(), preview: false, recording: false,
    shortcutText: '⌃⌥⇧⌘R', message: devMessage,
  };
  let previewStarted = 0;
  let receive: ((snapshot: Snapshot) => void) | undefined;
  const snapshot = () => structuredClone(state);
  const emit = () => receive?.(snapshot());
  function stopRecording() {
    state.recording = false;
    state.shortcutText = state.settings.shortcut.label;
    state.message = devMessage;
  }
  function keydown(event: KeyboardEvent) {
    if (!state.recording) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    if (event.key === 'Escape') stopRecording();
    else {
      const modifiers = `${event.ctrlKey ? '⌃' : ''}${event.altKey ? '⌥' : ''}${event.shiftKey ? '⇧' : ''}${event.metaKey ? '⌘' : ''}`;
      if (['Control', 'Alt', 'Shift', 'Meta'].includes(event.key)) state.shortcutText = modifiers || 'Press keys…';
      else {
        state.settings.shortcut.label = modifiers + (event.key === ' ' ? 'Space' : event.key.toUpperCase());
        stopRecording();
      }
    }
    emit();
  }
  return {
    start(callback: (snapshot: Snapshot) => void) {
      receive = callback;
      window.addEventListener('keydown', keydown, true);
      const timer = window.setInterval(() => {
        const progress = (performance.now() - previewStarted) / 6000;
        const preview = state.preview && progress < 1;
        const minute = preview ? progress * 1440 : currentMinute();
        if (preview === state.preview && minute === state.minute) return;
        state.preview = preview;
        state.minute = minute;
        emit();
      }, 50);
      return () => { clearInterval(timer); window.removeEventListener('keydown', keydown, true); receive = undefined; };
    },
    async postMessage({ action, value }: BridgeMessage): Promise<Snapshot> {
      state.message = state.recording ? 'Esc to cancel' : devMessage;
      switch (action) {
        case 'points': state.settings.points = structuredClone(value as Point[]); break;
        case 'falloff': state.settings.falloff = { ...value as Falloff }; break;
        case 'maximum': state.settings.maximum = value as number; break;
        case 'toggle': state.settings.paused = !state.settings.paused; break;
        case 'preview':
          state.preview = !state.preview;
          previewStarted = performance.now();
          state.minute = state.preview ? 0 : currentMinute();
          break;
        case 'shortcut':
          if (state.recording) stopRecording();
          else { state.recording = true; state.shortcutText = 'Press keys…'; state.message = 'Esc to cancel'; }
          break;
        case 'done': state.message = 'Dev mode · close this tab when done'; break;
        case 'quit': state.message = 'Dev mode · close this tab to quit'; break;
        case 'ready': break;
      }
      return snapshot();
    },
  };
}
