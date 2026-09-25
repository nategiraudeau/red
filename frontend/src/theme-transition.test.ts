import { expect, test } from 'bun:test';
import { paletteFrames } from './theme-transition';

test('only changed palette properties are animated', () => {
  const frames = paletteFrames(
    { '--text': '#000', '--surface': '#fff' },
    { '--text': '#fff', '--surface': '#fff' },
  );
  expect(frames).toHaveLength(33);
  expect(Object.keys(frames[0]).sort()).toEqual(['--text', 'offset']);
  expect(frames[16]['--text']).toBe('color-mix(in srgb, #000 50%, #fff)');
  expect(frames[0].offset).toBe(0);
  expect(frames[32].offset).toBe(1);
});

test('interrupted numeric palette transitions start from the displayed value', () => {
  const frames = paletteFrames({ '--theme-dark': '0.4' }, { '--theme-dark': '0' });
  expect(frames[0]['--theme-dark']).toBe('0.4');
  expect(frames[16]['--theme-dark']).toBe('0.2');
  expect(frames[32]['--theme-dark']).toBe('0');
});
