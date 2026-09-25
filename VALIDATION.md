# Validation

## Objective-C migration — 2026-09-22

- Removed all application Go source, Go tests, the module file, the cgo callback,
  and obsolete local Go build caches. Clang now builds the native executable;
  Bun still builds the React editor and TypeScript overlay.
- `make test` passed: native settings, runtime, display transitions, backdrop and
  sweep tests, plus 7 editor tests and 19 overlay tests.
- Native model tests cover midnight wrapping, exact points, constant schedules,
  maximum scaling, pause/preview behavior, DST repetition, timezone-dependent
  evaluation, validation, channel falloff boundaries, detached snapshots,
  version-one settings and legacy missing-falloff files, file permissions,
  round-trip persistence, invalid-input rejection, corrupt-file backups, and
  failed-save state preservation and temporary-file cleanup.
- Native runtime subprocess tests verify CLI parsing, cross-process lock
  contention, lock release, and SIGINT/SIGTERM/SIGHUP delivery to a cleanup
  handler on the main thread. Alternate config paths continue to share the
  per-user lock in the production entry point.
- The display transition harness exercises the real native store through
  `RedApp`: toggle, maximum edits, persistence, and restoration to paused output,
  with display writes replaced by a recording stub.
- `make build` passed with the macOS 12 deployment target. The app's code
  signature and Info.plist validate, and the packaged executable's `--help`
  command succeeds. Native linkage uses Apple frameworks and system libraries.
- Clang static analysis of `settings.m`, `runtime.m`, and `main.m` reported no
  issues. Searches found no remaining Go source, module files, or active Go
  build/callback dependencies.
- Physical display output, live editor interaction, and hardware-dependent
  lifecycle behavior were not revalidated during this migration. Earlier
  manual checks below are historical and do not establish those results for
  this build.

## Historical validation (before the native migration)

2026-09-21, M4 MacBook Air, macOS 26.6.2, Go 1.27.1.

## Completed

- Built and locally signed `dist/Red.app`; Info.plist and code signature validate.
- `go test ./...`, `go test -race ./...`, and `go vet ./...` passed.
- Unit coverage: midnight interpolation, exact control points, constant schedules, maximum scaling, full channel suppression, paused/resumed evaluation, input validation, persistence, corrupt-file preservation, and repeated local times during DST.
- A read-only diagnostic outside the development sandbox found one built-in 1280×832 display, with 1024 readable gamma samples and a successful read status. The sandbox itself reports no displays.
- Launched the native editor and inspected its rendered UI.
- Exercised adding, numerically editing, and removing a control point; inspected saved settings.
- Recorded a different shortcut, then restored the default.
- User physically verified Control+Option+Shift+Command+R from another app: Red switched from paused to scheduled.
- User physically verified the six-second test: mild tint, full red tint, then normal output restored.
- Graceful SIGTERM exits succeeded; the next instance acquired the single-instance lock.
- Verified the simplified editor: only graph axes, time/percentage values, and icon buttons. Audited every custom tooltip: at most two words.

## Popup and density update

- Popup content reduced from 312×112 to 248×88; editor content from 600×470 to 500×370.
- Icon buttons now use 16-point semibold symbols with visible surfaces, borders, and hover/pressed feedback. Table rows are denser; keyboard selection remains visible.
- Added temporary local/global mouse monitors while the popup is open, Escape handling, app-deactivation and Space-change dismissal. Monitors are removed when it closes and during shutdown. Outside clicks are passed through.
- Native UI verification: popup opens, clicking an editor row dismisses it and selects the row, and Escape dismisses it. Repeated open/close cycles work.
- Physical clicking into other apps/the desktop: verification requested from the user. Targeted automation events do not reliably model global desktop input.
- Rebuilt app; Go tests and vet passed after this update.

## Inline controls and shortcut feedback

- Editor now duplicates toggle, intensity, tint test, shortcut, and quit controls directly. Removed the Controls button.
- Saved shortcut is visible as key glyphs in both popup and editor.
- Recording displays “Press keys…”, held modifiers, and an Escape cancellation hint. The recorder keeps its feedback during scheduler refreshes and restores the saved binding display on cancel.
- Inspected the native accessibility tree: inline controls and shortcut values are present, with no Controls button. Full recording interaction verification was interrupted by concurrent desktop activity.
- Build, Go tests, and vet passed. The final follow-up narrows the popup monitor back to clicks/Escape; only the recorder monitors modifier changes.

## Remaining hardware-dependent checks

- External displays, HDR, sleep/wake, unplug/replug, fullscreen Spaces, and interactions with other color-adjustment software remain unverified.
- The app cannot execute cleanup after SIGKILL or a crash. `--reset` is the recovery path if macOS retains the tint.

API success and gamma table read-back are not evidence of physical light output. This report distinguishes software checks from direct visual confirmation.


## React editor migration

The editor now uses React + TypeScript in a bundle-local WKWebView. Its original
500 × 390 layout, labels, controls, and native window chrome are retained. The
menu-bar popup creation and interaction methods are unchanged.

Verified on macOS using a separate `/tmp/red-react-qa/settings.json`:

- Production TypeScript/Vite build and native Go/WebKit build succeed.
- Go tests and `go vet ./...` pass; frontend curve tests cover midnight wrapping,
  constant curves, curve-preserving insertion, collisions, bounds, and precise edits.
- Packaged app loads its offline editor and displays all controls.
- Add/remove persists through Go; exact-minute edits and percentage edits update
  the graph; invalid percentages show the existing validation text.
- Dragging updates the table, snaps to five-minute intervals, and saves on release.
- Intensity scaling displays the gray base curve and red scaled curve.
- Native shortcut recording opens from React; Escape cancels.
- Closing and reopening the editor retains saved settings.

This verification does not benchmark memory or frame time, or establish physical
color-output compatibility on additional displays. The display pipeline is unchanged.


## Display tint transitions

Tint changes now interpolate over 150 ms using the CSS ease-in-out timing curve
(cubic-bezier 0.42, 0, 0.58, 1). The native animation runs only while changing
tint, retargets from the last applied amount, and cancels immediately on restore.
`make test-native` tests the actual transition implementation with display writes
replaced by a recording stub, covering intermediate samples, repeated targets,
interruption, exact completion, and no writes after immediate restoration.
Physical display smoothness still depends on the display's gamma API support.
