# UI audit

Scope: the macOS SwiftUI shell (menu bar item and the six Settings panes:
General, Focus, Browsers, Emoji, Layout, Wallpaper).

## Summary

The interface uses native SwiftUI controls only: `Form`, `LabeledContent`,
`Toggle`, `Slider`, `Stepper`, `Picker`, `DatePicker`, `TextField`, `Button`,
`Menu` and `Label`, plus a native `NSSegmentedControl` hosted in the window
toolbar. There are no custom-drawn controls, hex colours or bespoke fonts. The
title bar is transparent and the toolbar floats as a capsule.

## Findings and fixes

| Finding | Fix |
| --- | --- |
| Pane switcher silently missing in the retained window | Native `NSSegmentedControl` in a real `NSToolbar`; SwiftUI does not populate a manually created `NSWindow`'s toolbar by itself |
| Force casts (`as!`) in Accessibility code | Checked type-id helpers (`axElement`, `axValue`) with one controlled bit-cast |
| Magic numbers spread across views and services | `Metrics.swift` (4 pt spacing scale, timing constants); `FRAME_EPSILON` in the Rust geometry |
| Dead config `show_picker` in Rust, Swift and C# | Removed |
| Wallpaper payload decoded unused fields | Reduced to the fields used; light/dark mode is shown in the UI |
| Static wallpaper path styled like a control | Native pull-down `Menu` (HIG: no control-like material behind static text) |
| Full-resolution wallpapers decoded for thumbnails | ImageIO downsampling with an `NSCache` |
| Carousel identity changed when a label changed | Identity is the image path |
| 30 s timer reverted a hand-picked wallpaper | Automatic choices are keyed by slot + rotation tick; a manual pick holds until that key changes |
| Rotation was deterministic (same order every cycle) | Seeded random image per rotation tick, stable within a tick and different across ticks/launches |
| Every random click synchronously wrote the desktop before updating the UI | UI updates immediately; system writes are coalesced to the last request and their elapsed time is logged |
| 6K preview decoded on the main thread | Async ImageIO downsample, cancelled when the path changes |
| Wallpaper always used fill scaling | Fill, Fit, Stretch or Center, matching macOS Desktop settings |
| Re-wrote the picture on every Space change | Skips screens that already show it |
| Empty or unreachable sources failed silently | Inline warning in the Wallpaper pane |
| Launch forced the automatic choice | The current desktop image and the automatic key are persisted, so a restart only changes the wallpaper when appearance or rotation advanced |
| Full-window glass hurt contrast | Opaque content; vibrancy only where the system uses it |
| Title bar had its own background | `titlebarAppearsTransparent` |
| Stepped sliders drew a tick per millisecond | Continuous sliders, values rounded in code |
| Fixed label widths | Intrinsic sizing |
| `TextEditor` for short lists | Vertical `TextField` with `lineLimit` |
| Permission buttons stayed after granting | Hidden once granted; status lives in General |

## HIG check

- **Controls**: native SwiftUI, standard sizes and styles.
- **Typography**: semantic styles only (`.title3`, `.caption`, `.body`).
- **Colour**: system colours (`.green`, `.orange`, `.red`, `.secondary`,
  `.windowBackgroundColor`); no literal RGB values.
- **Spacing**: 4 pt scale in `Metrics`, plus `Form`/`Section` layout.
- **Icons**: SF Symbols only.
- **Accessibility**: every control has a label; the icon-only remove button has
  an `accessibilityLabel`; materials respect Reduce Transparency and Increase
  Contrast; the window animation respects Reduce Motion.
- **Keyboard**: standard focus traversal; no gesture-only actions.
- **Dark mode**: semantic colours and materials only.
- **Settings window**: panes behind one toolbar switcher, last pane restored.

The pane switcher now lives in the window toolbar, as HIG prefers, and the
window keeps its own retained `NSWindow` so System Settings cannot dismiss it.

## Code hygiene

- `cargo fmt --check` and `cargo clippy --workspace --all-targets -- -D warnings`
  are clean.
- C-ABI functions that dereference raw pointers are `unsafe` with a documented
  safety contract; pointer-free entry points stay safe.
- Removed dead FFI surface (`di_focus_stats`, `di_login_settings_url`) and the
  unused `Core.defaultConfig` Swift wrapper.
- Replaced the deprecated `LSCopyAllHandlersForURLScheme` with
  `NSWorkspace.urlsForApplications(toOpen:)`.
- One deprecated call remains on purpose: `activateIgnoringOtherApps` is still
  required to force activation from an event tap (commented in the source).
- No force casts, TODOs, debug prints or unused `Metrics` tokens remain.

## Remaining notes

- The Windows WinUI shell is written but unverified on macOS; it must be built
  on Windows.
- `FocusService` and `WindowKeeperService` both keep their own per-process AX
  app cache. The low-level helpers are shared, but the caches are not.
- Slider ranges (2–30 pt drift, 5–1440 min rotation, …) are domain choices, not
  layout magic numbers.
- Apple does not publish the tiled-window margin size; the app uses 8 pt and
  follows the `EnableTiledWindowMargins` preference for on/off.
- Window matching uses the private `_AXUIElementGetWindow` symbol when
  available, with a title fallback.
- The local signing identity is self-signed and only valid on this machine.
- Wallpaper history keeps three entries in `UserDefaults`; the "Next" item
  only exists while folder rotation is on.
- The Wallpaper preview and carousel use native `ScrollView` + `LazyHStack` +
  `scrollTargetBehavior` (no third-party carousel dependency).
