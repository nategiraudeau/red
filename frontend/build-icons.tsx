import { renderToStaticMarkup } from 'react-dom/server';
import { icons, iconStrokeWidth } from './src/icons';

// Use the same vectors for AppKit template images and the React editor.
for (const [name, Component] of Object.entries(icons)) {
  const svg = renderToStaticMarkup(<Component size={24} color="black" strokeWidth={iconStrokeWidth} />);
  await Bun.write(`${import.meta.dir}/dist/icons/${name}.svg`, svg);
}
