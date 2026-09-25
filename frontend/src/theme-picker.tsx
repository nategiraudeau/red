import { memo } from 'react';
import { Icon } from './icons';

export type Theme = 'auto' | 'light' | 'dark';

function measureThemeOptions(element: HTMLDivElement | null) {
  if (element) element.parentElement?.style.setProperty('--expanded-width', `${element.getBoundingClientRect().width + 42}px`);
}

export const ThemePicker = memo(function ThemePicker({ theme, themeOpen, setTheme, setThemeOpen, themePicker, themeToggle }: {
  theme: Theme;
  themeOpen: boolean;
  setTheme: React.Dispatch<React.SetStateAction<Theme>>;
  setThemeOpen: React.Dispatch<React.SetStateAction<boolean>>;
  themePicker: React.RefObject<HTMLDivElement | null>;
  themeToggle: React.RefObject<HTMLButtonElement | null>;
}) {
  return (<div className="theme-picker" ref={themePicker}
        onBlur={event => {
          // Pointer actions dismiss on click, after their message update has started.
          if (event.target.matches(':focus-visible') && !event.currentTarget.contains(event.relatedTarget)) setThemeOpen(false);
        }}
        onKeyDown={event => { if (event.key === 'Escape') { event.stopPropagation(); setThemeOpen(false); themeToggle.current?.focus(); } }}>
        <button ref={themeToggle} className="theme-toggle icon" aria-label="Theme" title={`Theme: ${theme}`} aria-expanded={themeOpen} aria-controls="theme-options" onClick={() => setThemeOpen(open => !open)}><Icon name="palette" /></button>
        <div id="theme-options" className="theme-options" role="group" aria-label="Appearance" inert={!themeOpen}>
          <div className="theme-options-inner" ref={measureThemeOptions}>
          {(['auto', 'dark', 'light'] as const).map(option => <button key={option} aria-pressed={theme === option} onClick={() => { setTheme(option); setThemeOpen(false); themeToggle.current?.focus(); }}>{option[0].toUpperCase() + option.slice(1)}</button>)}
          </div>
        </div>
      </div>);
});

