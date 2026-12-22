# Focus without raising on macOS

## What public Accessibility allows

A read-only probe against every running app (`--ax-probe`) reports:

```
kAXFocusedWindow  settable = false   (app element)
kAXFocused        settable = false   (window element)
actions           = AXRaise
```

`AXUIElementSetAttributeValue` may return success, but the attributes are not
settable, so the writes do nothing. `AXRaise` is supported everywhere. The
public API can bring a window to the front, not focus it silently.

## What other projects do

[yabai](https://github.com/koekeishiya/yabai) focuses without raising through
private SkyLight functions:

- `_SLPSSetFrontProcessWithOptions(psn, windowID, kCPSUserGenerated)`
- `SLPSPostEventRecordTo(psn, bytes)` with a crafted 0xf8 byte event that
  makes a window key.

[AutoRaise](https://github.com/sbmpost/AutoRaise) copied that approach. It is
behind a compile flag (`FOCUS_FIRST`) and its README calls it experimental,
relying on undocumented private API with no guarantee of future support.

## Decision

The default stays on the public path: activate the app and raise the exact
window. That works for every app and is what the current toggles describe.

Silent focus would be an opt-in experiment only:

1. Resolve the SkyLight symbols at runtime; disable the option if they are
   missing.
2. Call the private focus path, then verify the intended window became key.
3. Fall back to `AXRaise` on any failure.
4. Keep it off by default and label it experimental in the UI.

The struct layout is version dependent, so this must never be the only path.
