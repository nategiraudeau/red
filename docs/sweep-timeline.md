# Resume sweep timeline

Runs when Red changes from paused to scheduled filtering. Startup already enabled,
schedule ticks, gain edits, and Preview day do not start it. The `filter` demo is
unchanged. Times below use the default speed and begin at the common start sent
to all ready web overlays, 120 ms after the resume request.

| Time | Web / ASCII | Channel filter | Residual blur |
| --- | --- | --- | --- |
| Request | Collect ready display overlays; schedule shared start. | Create neutral backdrop panels; hold permanent gamma neutral. Read scheduled intensity and shared G/B gains. | Starts at zero. |
| 0–450 ms | Crescent begins its right-to-left sweep. Passed cells leave fading rune residue. | Curved reveal follows the crescent with an 8%-of-screen-width lag and 45% inward feather. Intensity rises. | Leading edge follows the initial crescent; the rear clears slightly faster than the ASCII residue. Blur rises smoothly from zero to 15%. |
| 450–1,000 ms | Crescent continues; each cell's tail fades independently. | Continues toward the scheduled target. | Front travels with the crest while the slower rear stretches the band behind it; strength fades with the ASCII tail's easing curve. |
| 1,000 ms | Main crescent travel ends; residual ASCII remains. | Not yet at final intensity. | Still moving and fading. |
| 100 ms, after participating displays acknowledge | Web keeps sending native frames. | Begin a 600 ms smoothstep handoff: ramp permanent gamma in while compensating the overlay gains. | Remains active beneath the tail; channel handoff does not remove it. |
| 1,000–2,500 ms | Remaining glyphs and alpha fade to blank. | Permanent gamma follows schedule/gain edits normally. | Wider band fades to zero at 2,100 ms, leaving the final 400 ms of ASCII residue unblurred. |
| 2,500 ms | Send final frame, resolve completion, clear web animation and timers. | Permanent filter stays active. | Zero intensity. Remove temporary panels and native watchdog after all participating displays finish. |

## Motion and strength

Let `s` be `OVERLAY_SPEED_MULTIPLIER`, `T = 1,000 / s` ms, and
`D = 2,500 / s` ms. Handoff starts at `max(0, T − 900)` and lasts
600 real ms. During overlap the temporary intensity also converges to the
final target, completing at 700 ms at default speed. Main crescent motion uses the existing 60-logical-FPS clock
and custom total-horizontal-travel Bezier driver with controls
`(0,0), (0.52,0.84), (-0.17,1), (1,1)`. Late frames skip forward rather than
extending the animation. Native masks consume web samples. A native 60 Hz timer requests each web sample
because occluded WKWebViews can throttle JavaScript timers to one second and
suspend repaint callbacks. At most one evaluation is in flight per display;
late work skips forward using the same absolute elapsed time. Tokens reject
queued ticks from a cancelled sweep. The host timer stops on completion,
cancellation, navigation, web-process termination or its deadline. Browser-only
previews retain the JavaScript scheduler. WebKit IPC is not a hardware frame-lock
guarantee.

- **Channel:** intensity is `effective × sweepDriver(clamp(t / (T + 350)))`.
  Gains use the same `ChannelGain` function as permanent gamma, with red unchanged.
  The reveal has its own travel distance, driven by the same sampled crescent
  easing. Its endpoint extends beyond the farthest viewport corner by the 8%
  radial lag, 45% inward feather, and another 5% of screen width. Thus the entire
  feather clears the screen at the end of the original 1-second travel, before
  settlement or handoff. It starts at the original offscreen radius. During handoff intensity converges to the target by `max(0, T − 900) + 600`;
  the later opaque mask is only an optimization.
- **Blur motion:** independently animate both boundaries. The front uses the
  exact sampled radius and tapered leading edge of the original crescent over
  `T`. The rear stretches the motion driver over `0.84 × D`, with a 12%-of-width radial
  lag and a trailing band extension of 1.6 times the ASCII half-band. Both edges
  have 45%-of-screen-width feathering. The front exits with the crescent while
  the rear continues clearing the residual region. This is an expanding and
  receding mask, not a single translated crescent or an exact per-glyph mask.
- **Blur intensity:** smoothstep from zero to 15% over the first `0.45 × T`;
  then fade to zero at `0.84 × D` (2,100 ms at default speed) using the exact `tailOpacity` function used by ASCII
  residue (`cubic-bezier(0.16, 0.7, 0.3, 1)`). Here 15% means a maximum Gaussian
  radius of **3 points** against the 20-point reference range. The final exit is
  a fade, rather than holding strength until the mask moves completely offscreen.
- **ASCII:** original 12 crest glyphs, 24 tail glyphs, 40% residual opacity,
  rune variation, and per-cell 1,500 logical ms decay remain unchanged.
- Completion waits for both the channel settlement and the blur/ASCII tail:
  `max(T + 350, D)`. At ordinary speeds the channel hands off first.

Bottom to top: desktop → blur panel (`NSStatusWindowLevel − 2`) → channel panel
(`− 1`) → ASCII web overlay (status level). Blur softens the backdrop beneath
the glyphs. Curved native masks use small interpolated geometry-only alpha
textures, never screen captures. Each display has its own viewport geometry.
The handoff runs at 60 Hz for 0.6 seconds, using `t²(3 − 2t)`. Permanent
gamma intensity rises from zero to the target; temporary channel gains are
divided by the current gamma gains to avoid deliberately doubling suppression
on already-covered content. The menu bar and other surfaces above the overlay
therefore gain tint gradually. At 700 ms the channel panels are removed entirely; only residual blur
remains. Closing a surface explicitly clears its filters and mask, detaches its
backdrop layer, flushes the transaction, and orders the window out before closing.
Spaces refreshes do not recreate retired channel panels.

## Interruptions and verification

Pause, replay, and preview cancel active effects; generation tokens reject stale
frames. Reduce Motion skips the animation. Missing ready overlays or unavailable
private compositor APIs fall back to ordinary gamma. Screen changes and wake
finish effects before replacing web surfaces. A watchdog prevents a stalled web
process from leaving neutral gamma or temporary panels indefinitely. Quit removes
overlays and restores captured gamma tables. Gain/schedule changes update both
the current target and permanent gamma after its handoff.

The compositor and gamma operate at different color-pipeline stages. Same-turn
handoff with shared gain math avoids an intentional doubled tint, but physical
smoothness still needs on-display verification, especially with HDR and custom
profiles.

`overlay/src/sweep-timeline.ts` defines timing; `main.ts` sends samples;
`RedSweepController` separates channel handoff from residual-blur completion;
`sweep_mask.h` generates geometry. `make test-native` checks lifecycle, gain
handoff, cancellation, multi-display completion, and masks. Overlay tests check
motion, the 15% envelope, and tail completion; `make test-overlay` exercises real
WebKit delivery. These tests do not establish physical visual quality.
