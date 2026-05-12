# AltTabMac

AltTabMac is a native macOS app switcher inspired by `alttab_windows`. Its goal is not only to replace keyboard Alt-Tab, but to make macOS window management much faster for pure mouse workflows.

With a mouse side button, wheel, and pointer warp, you can call a Dock-like switcher in the middle of the screen, select apps, cycle windows, hide/show windows, and jump back to recent work without moving to the screen edge or reaching for the keyboard.

## Why This Exists

macOS has good window APIs, but the default Dock and app switching flow is slow for users who prefer mouse-first interaction:

- the Dock lives at the screen edge instead of near the pointer
- hidden Dock reveal has delay and animation
- switching multiple windows of the same app requires extra actions
- app/window order is not optimized for repeated pointer movement
- mouse side buttons are not first-class global shortcuts

AltTabMac focuses on reducing that interaction cost. The switcher appears where the pointer can act immediately, keeps visual order stable during wheel interaction, and lets the user manage windows with only mouse buttons and scroll direction.

## Features

- Native AppKit switcher panel, optimized for fast show/hide with no transition animation
- Configurable global shortcuts for opening the switcher
- Mouse side button shortcuts, including side button 4 / 5 style triggers
- Configurable long-press action on the switcher shortcut, with adjustable hold time
- Built-in long-press Mission Control trigger for full-window overview workflows
- Optional long-press actions for replaying a keyboard shortcut, opening an app, or running a shell command
- Long-press pointer handling: restore before warp, keep current position, or warp to screen center
- Per-app global shortcuts with direct record and clear controls
- Mouse warp to the selected app icon, with restore behavior
- Left click to focus or restore the selected app
- Wheel up/down behaviors for window cycling, show, hide, or toggle modes
- Separate single-window and multi-window wheel semantics
- Stable visual ordering while the switcher is open, avoiding icon flicker during wheel input
- MRU app ordering, pinned app positions, and optional center-first visual layout
- Right-click app menu for focus, hide/show, close, force quit, pin, and shortcut recording
- Cross-space and fullscreen-friendly app fallback behavior
- Optional macOS Dock integration:
  - hide the system Dock
  - set Dock autohide delay to zero
  - set Dock autohide animation duration to zero
  - experimental native Dock UI bridge
- Menu bar controller, settings window, JSON preferences, login item support, and update check

## Permissions

AltTabMac needs macOS Accessibility permission so it can observe global input and focus application windows.

Screen Recording is reserved for future thumbnail capture work. The current switcher does not require it for basic app and window switching.

## Build

```bash
./Scripts/package_app.sh
open dist/AltTabMac.app
```

For development:

```bash
swift build
```

The packaged app is generated at:

```text
dist/AltTabMac.app
```

## Performance Notes

The app is implemented as a native Swift/AppKit menu bar app. The hot path is based on global event handling, cached app/window state, and direct Accessibility operations instead of a heavy web UI layer. Default wheel actions are idempotent where possible, so repeated scroll bursts do not keep triggering unnecessary hide/show work.
