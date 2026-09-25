import type { Falloff, Point } from './curve';

export type Settings = {
  version: number;
  falloff: Falloff;
  paused: boolean;
  maximum: number;
  points: Point[];
  shortcut: { keyCode: number; modifiers: number; label: string };
};

export type Snapshot = {
  settings: Settings;
  minute: number;
  preview: boolean;
  recording: boolean;
  shortcutText: string;
  message: string;
};

export type Action =
  | 'ready' | 'presented' | 'theme' | 'falloff' | 'points' | 'maximum'
  | 'toggle' | 'preview' | 'shortcut' | 'done' | 'quit';

export type BridgeMessage = { action: Action; value?: unknown };
