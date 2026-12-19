# UI audit

Scope: the macOS SwiftUI shell (menu bar item, Settings window and its four
tabs).

## Summary

The interface uses only native SwiftUI controls: `TabView`, `Form`,
`LabeledContent`, `Toggle`, `Slider`, `Picker`, `TextField`, `Button` and
`Label`. There are no custom-drawn controls, hex colours or bespoke fonts.

## Fixed in this pass

| Finding | Fix |
| --- | --- |
| Stepped sliders drew a tick for every millisecond | Continuous sliders; values are rounded in code |
| Fixed label widths (`58`, `150`) | Intrinsic sizing |
| `TextEditor` used for short lists | Vertical `TextField` with `lineLimit` |
| Extra `padding(12)` around the `TabView` | Removed; `Form` supplies standard margins |
| "Grant…" buttons stayed visible after granting | Hidden once the permission is granted |
| `HStack` + `Spacer` status rows | `LabeledContent` |
| Parenthetical explanations in headers | Section footers |
| Opaque window background | Opaque content area; the sidebar keeps the system's native vibrant material. Full-window glass was removed because it hurt contrast and is not the HIG pattern |
| Settings window buried after closing System Settings | Re-fronted when the app becomes active |
| Linked binary recorded `sdk 14.0` | Explicit `-platform_version … 26.5`, so macOS applies the current design |

## HIG check

- Controls: native SwiftUI, standard sizes and styles.
- Typography: semantic system styles only (`.title3` for the emoji preview,
  `.caption` for footnotes).
- Colour: system colours (`.green`, `.orange`, `.red`, `.secondary`); no literal
  RGB values.
- Spacing: supplied by `Form` and `Section`; no magic numbers left.
- Icons: SF Symbols only.
- Accessibility: every control has a text label; the icon-only remove button
  has an `accessibilityLabel`; materials respect Reduce Transparency and
  Increase Contrast automatically.
- Keyboard: standard focus traversal; no gesture-only actions.
- Dark mode: semantic colours and materials only.

## Remaining notes

- The activation counter is diagnostic; it could move behind an "Advanced"
  disclosure if the tab feels busy.
- A browser rule row combines native controls; a `Table` would scale better
  with many rules but is heavier for the small counts expected here.
- The app is ad-hoc signed, so macOS ties Accessibility/Input Monitoring grants
  to the exact build. Rebuilding requires granting again; a Developer ID
  certificate would remove that.
- Liquid Glass for standard controls comes from linking against the current
  SDK. Custom surfaces can additionally use `.glassEffect()` on macOS 26+.
