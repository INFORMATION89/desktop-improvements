# UI audit

Scope: the macOS SwiftUI shell (menu bar item and the six Settings panes:
General, Focus, Browsers, Emoji, Layout, Wallpaper).

## Summary

The interface uses native SwiftUI controls only: `TabView`, `Form`,
`LabeledContent`, `Toggle`, `Slider`, `Stepper`, `Picker`, `DatePicker`,
`TextField`, `Button`, `Menu` and `Label`. There are no custom-drawn controls,
hex colours or bespoke fonts. The window title bar is transparent and the pane
switcher is a native `TabView` with text tabs.

## Findings and fixes

| Finding | Fix |
| --- | --- |
| Pane switcher silently missing in the retained window | Native `TabView` pill tabs in the content; SwiftUI does not populate a manually created `NSWindow`'s toolbar |
| Force casts (`as!`) in Accessibility code | Checked type-id helpers (`axElement`, `axValue`) with one controlled bit-cast |
| Magic numbers spread across views and services | `Metrics.swift` (4 pt spacing scale, timing constants); `FRAME_EPSILON` in the Rust geometry |
| Dead config `show_picker` in Rust, Swift and C# | Removed |
| Wallpaper payload decoded unused fields | Reduced to the fields used; light/dark mode is shown in the UI |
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
- **Settings window**: numbered panes behind one switcher, last pane restored.

Known deviation: the pane switcher is a `TabView` at the top of the content
rather than in the window toolbar. HIG prefers a toolbar for settings panes,
but a SwiftUI toolbar is not installed when the window is created manually
(needed so System Settings cannot dismiss it).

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
