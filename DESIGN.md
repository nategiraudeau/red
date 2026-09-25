# Red: scheduled macOS RGB filter

Status: migrated to an Objective-C application with a React editor. 2026-09-22. See README.md and VALIDATION.md for actual behavior and test coverage.

## Goal and confirmed requirements

A personal macOS app that lives in the macOS menu bar without a Dock icon. It changes screen tint throughout the day, has a system-wide toggle shortcut, and exposes maximum intensity and a daily schedule. The user explicitly chose an arbitrary curve with multiple time/intensity points.

The native application uses Apple frameworks and Clang; Bun builds the editor and overlay. See VALIDATION.md for completed checks and remaining display compatibility tests.

## Premises and boundaries

- “Background” means a regular user app with no Dock icon; no daemon or privileged service is necessary.
- Objective-C owns scheduling, state, validation, persistence, AppKit UI, display control, and shortcuts. The bundled React editor sends field-specific changes through WKWebView; it does not own saved settings.
- Full intensity means preserving red output and setting green and blue output tables to zero. This removes those digital channels; it is not a guarantee of zero physical green/blue wavelengths from a display panel.
- The daily schedule repeats in local wall-clock time. Sunset calculation and location access are unnecessary for this version.
- All supported connected displays share one schedule initially. Per-display customization can follow actual need.

## Implementation choice

Use one native AppKit event loop and a native settings store. The editor remains a bundled React/TypeScript webview, and the independent overlay remains a bundled TypeScript webview. Native settings calls pass dictionaries directly; only webview messages and on-disk settings use JSON. This avoids a second native runtime and its language bridge.

Permanent channel suppression uses gamma tables. Temporary native compositor filters support the resume sweep; ordinary translucent alpha overlays cannot independently suppress green and blue without obscuring the desktop.

## Recommended behavior

UI preference (user confirmed): almost no text. Use icons for controls, retain numeric values, and limit all tooltips to one or two words. No visible headings, captions, legends, or table headers. Show actionable errors only when needed.

Menu bar popover: play/pause, intensity slider and percentage, curve icon, test icon, keyboard icon, and power icon. An error icon appears only when needed.

Curve editor: a 24-hour graph with time on the horizontal axis and intensity from 0–100% vertically, a current-time marker, and editable time/intensity rows. Add/remove points and drag graph handles; numeric rows provide precise, keyboard-accessible editing. Show the effective curve after the maximum-intensity multiplier. Apply validated edits live and save atomically; retain the last valid schedule on invalid input.

Proposed initial schedule, freely editable:

| Time | Intensity |
| --- | --- |
| 00:00 | 100% |
| 06:00 | 100% |
| 08:00 | 0% |
| 18:00 | 0% |
| 22:00 | 100% |

Piecewise linear interpolation makes every segment predictable without overshoot. Interpolate from the final point to the first point on the following day. One point means constant intensity. Reject an empty schedule, duplicate times, invalid times, and percentages outside 0–100. Use local time; recompute on wake, timezone changes, and clock changes. During DST repetition the same wall time has the same value; skipped times advance to the current wall time.

Let s(t) be the interpolated schedule in [0,1], and m the maximum slider in [0,1]. Effective suppression a = m × s(t). Scale baseline red/green/blue tables by [1, 1−a, 1−a]. At a=1, green and blue tables contain only zeros. Saturated green/blue content becomes black; it is not converted into red luminance.

The global shortcut toggles between scheduled and paused. Paused restores normal colors immediately and remains paused until toggled again, including across app restarts. Resuming uses the schedule's current value. At a scheduled value of zero, resuming has no visible effect; state remains visible in the menu. Toggle once per press, ignoring key repeat.

The proposed default is Control+Option+Shift+Command+R. It is a candidate, not a verified universally conflict-free binding. Check system-reserved combinations and request exclusive global registration. Show a useful conflict message and a shortcut recorder when registration fails. Registration cannot detect every application's local shortcuts or future bindings, so keep the shortcut editable. Verify behavior with the user's everyday apps and while the app's menu is open.

## Architecture

- The native entry point runs AppKit on the main thread. Dispatch signal sources route SIGINT, SIGTERM, and SIGHUP to orderly app termination on that thread.
- `RedSettingsStore` handles cyclic schedule interpolation, validation, and application state. Existing version-one settings remain compatible, including legacy files without channel falloff.
- `RedApp` owns NSStatusItem/popover/settings controls, display/wake notifications, and RegisterEventHotKey. Separate controllers own display filters and overlays.
- Settings writes use a same-directory temporary file, fsync, and atomic rename. Invalid originals are copied to timestamped backups before replacement; failed saves retain the last accepted in-memory state.
- Package as Red.app with LSUIElement=true. Launch by double-click or `open`; an ordinary local build script creates the bundle. Login launch, public distribution, notarization, and CI releases are explicitly deferred.
- Store versioned settings atomically in the user's Application Support/Red directory. Preserve invalid files for diagnosis and fall back to safe defaults without applying full intensity unexpectedly.
- Read and retain unmodified display tables before first application. Never recapture Red's tinted table as a baseline or repeatedly compound the filter.
- Update at a modest interval while the effective value changes; skip redundant display writes. Recompute immediately after edits, toggle, wake, or display changes.
- Restore owned display baselines on pause and orderly quit. Provide an explicit ColorSync reset recovery command. Do not assume cleanup executes after a crash or SIGKILL; test OS behavior and add a narrowly scoped watchdog only if needed.
- Detect second instances to avoid two processes fighting over display tables. Show errors per display rather than silently claiming all displays are filtered.

## Compatibility and validation

The first implementation milestone is a short, automatically reverting physical-display test on this Mac. Set a mild tint, then briefly test red-only output, and restore colors. API success and reading the table back are insufficient evidence that output changed. User observation of the actual display is required; screenshots need not capture a hardware output transform.

Test built-in and external displays, fullscreen Spaces, sleep/wake, unplug/replug, and pause/quit restoration. Establish behavior with Night Shift, True Tone, and other display tools: avoid competing writers and document the tested setup rather than silently changing system preferences. Check HDR separately before claiming support.

Automated tests should cover interpolation across midnight, exact control points, single-point schedules, validation, maximum scaling, full suppression, pause/resume semantics, and settings persistence. Native integration requires testing on a logged-in macOS desktop.

Acceptance: no Dock icon; visible menu item; global shortcut works in other apps; curve and maximum persist; 100% × 100% yields zero green/blue digital tables with visually confirmed output; normal colors return on pause and quit; display lifecycle changes do not leave a stale or compounded filter.

## Evidence and remaining uncertainty

- [Apple: LSUIElement](https://developer.apple.com/documentation/bundleresources/information-property-list/lsuielement) documents Dock-hidden agent apps.
- [Apple: NSStatusItem](https://developer.apple.com/documentation/appkit/nsstatusitem) provides the menu bar entry.
- The installed CoreGraphics CGDirectDisplay.h declares CGGetDisplayTransferByTable, CGSetDisplayTransferByTable, and CGDisplayRestoreColorSyncSettings. The installed CarbonEvents.h documents global and exclusive hotkey registration.
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) demonstrates native global shortcut registration without a permission dialog; its approach is a reference, not a required Swift dependency.
- [Apple developer forum: gamma API failure](https://developer.apple.com/forums/thread/819331) includes an Apple engineer's reproduction on M5 Max where setting and reading tables succeed but the screen does not change. This is not proof of failure on this M4 or proof of a fix on macOS 26.6.2.

Next physical validation: observe the built app's automatically reverting red-only test on the actual Mac. The implementation includes a first-launch editor, starts paused, and saves graph drags on release. See VALIDATION.md for completed checks and remaining hardware-dependent checks.
