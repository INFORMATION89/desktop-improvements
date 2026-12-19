# How the AutoRaise problems are fixed

AutoRaise is an Objective-C++ menu-bar/CLI tool that raises and focuses the
window under the pointer. Two complaints drove this part of the project.

## 1. "It does not open on login, even after I enabled it"

### Why it happens

Launch-at-login is usually implemented as a one-shot toggle:

- the registration is attempted once, when the switch flips;
- if the app is later updated, re-signed or moved, the login item keeps
  pointing at the old bundle and silently fails;
- on macOS 13+ a registration can be in `requiresApproval` and never start
  until the user approves it in System Settings, which the app does not surface;
- registration errors are swallowed, so the switch looks "on" while nothing is
  registered.

### What this project does

`crates/di-core/src/login.rs` turns this into a desired-state problem:

```rust
plan(desired, status, registered_path_matches) -> LoginAction
```

- `Enabled` + matching path → nothing.
- `Enabled` + stale path → `ReRegister` (unregister, register the current path).
- `NotFound` / `Disabled` → `Register`.
- `RequiresApproval` → `OpenSystemSettings` (deep link to Login Items).
- User turned it off → `Unregister`.

The macOS shell (`LoginItemManager.swift`) calls this on every launch and every
settings change, uses `SMAppService.mainApp`, stores the registered bundle path
in `UserDefaults`, and reports errors. The Windows shell (`LoginItem.cs`) uses
the same planner for the `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`
value and rewrites it when the executable moved.

## 2. "It takes way too long to change focus"

### Why polling is slow

The classic design is:

```
every 50 ms:
    read pointer
    if pointer stopped and delay elapsed:
        ask Accessibility for the window under the pointer
        ask Accessibility for the focused window
        try to activate the target, sometimes with retries/sleeps
```

Every stage adds up: the 50 ms poll is the *minimum* latency, `delay` is
expressed in multiples of that poll, and repeated AX queries and activation
attempts run on the same path. Requiring the mouse to stop makes it worse.

### What this project does

`crates/di-core/src/focus.rs` is an event-driven state machine:

| Old behaviour | New behaviour |
| --- | --- |
| 50 ms polling loop | listen-only event tap, decisions on each pointer event |
| `delay` in poll units | `settle_ms` (default 16 ms) + optional `delay_ms` |
| AX query every tick | hit-test in the shell, one window identity per move |
| repeated focus attempts | activate once per window, then cooldown |
| always running timer | `next_deadline_ms()` timer, sleeps until work is due |
| re-focus already focused window | never reactivates the same window |

The engine also keeps:

- a **cooldown** so two overlapping windows cannot ping-pong focus;
- **ignore lists** for apps and titles (glob or substring);
- **stay-focused** apps that keep focus while the pointer is elsewhere;
- **mouse-delta** filtering so hand jitter does not reset the settle clock.

On macOS, `FocusService.swift` adds:

- `CGWindowList` hit-testing (fast, no AX round-trip per move);
- AX window-list caching per PID;
- window matching by `CGWindowID` through `_AXUIElementGetWindow` when
  available, with a title fallback;
- raising/focusing only when the engine returns `Activate`.

The unit test `focuses_one_frame_after_pointer_stops` asserts that the next
deadline is no more than 16 ms away after the pointer stops, versus a 50 ms
polling floor in the old design.

## Verifying

```bash
cargo test --workspace
./scripts/check-macos.sh   # Rust tests + Swift FFI smoke test
```
