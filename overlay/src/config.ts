// Positive master animation speed: 1 = original, 2 = twice as fast, 0.5 = half speed.
// Scales the crescent, tail fade, and rune motion together.
export const OVERLAY_SPEED_MULTIPLIER = 1;

export const OVERLAY_COLOR = '#ff2929';
export const OVERLAY_FONT_WEIGHT = 700;

// Index by normalized visible strength: orange at the faintest edge, the
// current overlay red at the crest. Cache colors instead of allocating per cell.
const fadedGreen = 140;
const crestGreen = 0;
const blue = 0;
export const RIPPLE_COLORS = Array.from({ length: 256 }, (_, strength) => {
  const fade = 1 - strength / 255;
  const green = Math.round(crestGreen + (fadedGreen - crestGreen) * fade);
  return `rgb(255, ${green}, ${blue})`;
});
