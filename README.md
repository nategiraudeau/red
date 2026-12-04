# red

```bash
make build && open dist/Red.app
```

---

daily display tinting for macOS

reduces green and blue output based on a curve you can edit

runs locally in the menu bar

no dock icon or account

built with objective-c, react, typescript, and bun

| [Watch the tint toggle](docs/footage/tint-toggle.mp4?raw=true) | [Watch the curve editor](docs/footage/curve-editor.mp4?raw=true) |
| :---: | :---: |
| [![MacBook display with red tint enabled](docs/footage/tint-toggle.jpg)](docs/footage/tint-toggle.mp4?raw=true) | [![Red’s tint schedule and curve editor on a MacBook](docs/footage/curve-editor.jpg)](docs/footage/curve-editor.mp4?raw=true) |

## quick start

### requirements

- macOS 12 or newer

- bun 1.3.11 or newer

- xcode command line tools (`xcode-select --install`)

### run

```bash
make build
open dist/Red.app
```

this installs the web dependencies, checks typescript, builds both web apps, and packages the native app in `dist/Red.app`

you can move `Red.app` into Applications

the app is signed locally for your mac's architecture; public distribution and notarization are not configured

### first launch

red opens the curve editor and starts paused

click the eye icon to preview the whole day in 6 seconds

the preview works while paused and restores the previous output when it finishes

click the eye again to stop early

click play to start following the schedule

the default daytime intensity is 0%, so starting it during the day may not visibly change anything

### how it works

- the curve sets the filter intensity at each time of day

- points connect with straight lines and wrap across midnight

- the intensity slider scales the whole curve

- green and blue falloff can be adjusted separately

- at full filter intensity, green and blue output are zero and red is preserved

- one point makes the filter constant all day

- the schedule follows local time, including timezone changes

### default schedule

```txt
00:00  100%
06:00  100%
08:00    0%
18:00    0%
22:00  100%
```

### what it looks like

- a small menu-bar popup and a separate curve editor

- the editor follows the system light or dark appearance

- the red line shows the schedule after intensity scaling

- the gray line and handles show the underlying schedule

- the green and blue dashed lines show channel suppression

- the vertical dashed line shows the current time

- resuming plays a red ascii crescent across the screen

### controls

- play/pause = switch between the schedule and normal display output

- intensity slider = scale the entire daily curve

- curve icon = open the editor

- eye icon = preview the day using the current intensity and falloff settings

- drag a point = change its time and intensity (times snap to 5 minutes)

- double-click a table cell = enter an exact time or intensity (any minute is allowed)

- add point = split the longest interval without changing the curve

- remove point = delete a point, keeping at least one

- popup X or editor `× Quit` = quit and restore display colors

closing the editor window keeps red running in the menu bar

opening the app again shows the editor

the popup closes when you click outside it, press escape, switch apps, or change spaces

### green and blue falloff

- drag the `G` and `B` handles to change how quickly each channel disappears

- lower positions suppress the channel faster; higher positions suppress it more slowly

- hover a handle to see its half-output intensity

- arrow keys adjust it by 1%; escape cancels a drag

- the inline `G` and `B` fields accept values from `0` to `1`

- press enter or click away to save a field; escape cancels

- `0` suppresses the channel at any positive filter intensity

- `1` preserves the channel until full filter intensity

both channels reach zero output at full filter intensity

pausing restores normal output regardless of falloff

### keyboard shortcut

- `ctrl + option + shift + cmd + r` = toggle paused/scheduled by default

- click the shortcut in the popup or editor to record a different one

- escape or clicking the button again cancels recording

red checks macOS reserved shortcuts and asks for exclusive registration, but cannot detect every app's local shortcuts

### settings

changes save automatically, including whether red is paused

settings live here:

```txt
~/Library/Application Support/Red/settings.json
```

if settings are invalid, red starts paused, shows a warning, and backs up the file before replacing it

quit red before editing the file manually

### display behavior

- red uses CoreGraphics gamma tables to filter display channels

- the editor and overlay load bundled files locally

- no accessibility or screen recording permission should be needed

- the filter targets the logged-in desktop session, not the lock or login screen

- display changes and wake cause the filter to reapply

- normal quit restores captured display colors

try the day preview on your actual display before relying on it

a successful api call does not prove the physical display changed, and screenshots may not include the tint

use one color-adjustment app at a time; night shift, true tone, hdr, color profiles, and other display tools can interact with the same output

red does not change those system preferences

at full intensity, saturated green or blue content becomes black; digital channel values are not a guarantee of a panel's physical light output

### recovery and command-line options

read-only display diagnostic:

```bash
./dist/Red.app/Contents/MacOS/Red --diagnose
```

if a crash or forced kill leaves a tint behind, quit red and restore system ColorSync colors:

```bash
./dist/Red.app/Contents/MacOS/Red --reset
```

this restores the system profile, not another display app's custom adjustments

open the editor when launching the executable directly:

```bash
./dist/Red.app/Contents/MacOS/Red --settings
```

use a separate settings file for development:

```bash
./dist/Red.app/Contents/MacOS/Red --config /tmp/red-test/settings.json --settings
```

only one instance runs per user, even with a separate settings file

### what it's built with

- objective-c and Apple frameworks for the native app and display control

- react and typescript for the curve editor

- typescript for the ascii overlay

- scss for styles

- bun for packages, web builds, tests, and development servers

- WKWebView for the editor and transparent overlay

- json for settings

### editor development

```bash
bun install --cwd frontend --frozen-lockfile
bun run --cwd frontend dev
```

then open:

```txt
http://127.0.0.1:5173
```

browser development uses mock settings that reset on reload and do not change your display

curve editing, intensity, pause/resume, preview, and shortcut recording work with those mock settings

production builds use the native app

### overlay development

quit any running red instance, then run these in separate terminals:

```bash
bun install --cwd overlay --frozen-lockfile
bun run --cwd overlay dev
```

```bash
RED_OVERLAY_DEV_URL=http://127.0.0.1:5174/ ./dist/Red.app/Contents/MacOS/Red
```

only loopback http urls are accepted for this development override

set `PORT` to change either development server's port

restart the server after changing build configuration or dependencies

### overlay behavior

- one transparent, click-through window per screen

- blank until an animation or other content is drawn

- resuming triggers the crescent; schedule ticks, previews, and starting already enabled do not

- pausing cancels it and clears the trail

- reduce motion suppresses the animation

- the display tint also affects overlay colors

- full-screen apps and spaces behavior need checking on the actual display setup

change `OVERLAY_SPEED_MULTIPLIER` in `overlay/src/config.ts` to adjust animation speed (`1` = normal, `2` = twice as fast, `0.5` = half speed)

add grid content in `overlay/src/content.ts` with `grid.write(column, row, text)`

the grid uses zero-based coordinates and 8 × 16 css-pixel cells; wide characters and grapheme clusters are not supported

native channel and blur masks coordinate with the web animation, then hand back to the regular gamma filter

the full animation timing and rendering details are in [the sweep timeline](docs/sweep-timeline.md)

### tests and builds

```bash
make test
bun run --cwd frontend build
bun run --cwd overlay build
```

check actual overlay loading and window behavior (briefly shows the overlay):

```bash
make test-overlay
```

### project files

- `cmd/red/settings.m` = schedule, validation, settings storage, and backups

- `cmd/red/main.m` / `runtime.m` = startup, command-line options, single-instance lock, and signal cleanup

- `cmd/red/bridge_darwin.m` = menu-bar popup, editor host, shortcuts, and app lifecycle

- `cmd/red/channel_filter_darwin.m` = gamma filtering, tint transitions, restoration, and diagnostics

- `cmd/red/backdrop_filter_darwin.m` = temporary native channel and blur masks

- `cmd/red/overlay_darwin.m` = transparent windows for each screen

- `cmd/red/overlay_webview_darwin.m` = overlay webview host

- `frontend/src` = curve editor and interactions

- `overlay/src` = ascii grid, animation, and styling

- `scripts/build.sh` = local app packaging

- `scripts/webview.ts` = shared web bundler and development server

- `tests` = native model, runtime, display, and overlay checks
