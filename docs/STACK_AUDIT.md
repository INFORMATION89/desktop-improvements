# Stack audit and task list

Read-only audit of `main` at `cd93c12` on 2026-12-26. It covers the Rust core
and FFI, the macOS SwiftUI shell, the Windows WinUI shell, build scripts and
docs. No app code changed. This file is the only addition.

Checks run on macOS:

- `cargo test --workspace`: 69 tests passed (65 in `di-core`, 4 in `di-ffi`).
- `cargo fmt --check`: clean.
- `cargo clippy --workspace --all-targets -- -D warnings`: clean.
- `./scripts/build-macos.sh`: release app builds and launches.
- The Windows shell was only read. It was not built or run.

Each task names a short-lived branch to create from `main`. Leave
`drag/modern-api` (`0fe7b39`) untouched and unmerged until a real mouse drag
has been checked.

## Task index

| ID | Priority | Task | Branch |
| --- | --- | --- | --- |
| 1 | P1 | Report real focus changes to the Rust core (macOS) | `fix/focus-state-sync` |
| 2 | P1 | Make silent focus match `FOCUS_RESEARCH.md` or drop it | `fix/focus-silent-path` |
| 3 | P1 | Fix Wallpaper Previous so it walks the history | `fix/wallpaper-previous` |
| 4 | P1, Windows | Report focus results to the core and parse the action | `fix/windows-focus-core-sync` |
| 5 | P1, Windows | Expand every shortcode form and clear the hook buffer | `fix/windows-emoji-hook` |
| 6 | P2 | Fix full-screen and popup geometry | `fix/focus-geometry` |
| 7 | P2 | Separate carousel item kinds from display labels | `fix/wallpaper-carousel-actions` |
| 8 | P2 | Move remaining UI literals into `Metrics` | `chore/metrics-ui-tokens` |
| 9 | P2 | Reconcile the audit and README drift | `docs/audit-refresh` |
| 10 | P2 | Fix FFI safety contracts and NUL handling | `docs/ffi-safety-contracts` |
| 11 | P2, Windows | Refresh the emoji preview and debounce saves | `fix/windows-ui-saves` |
| 12 | P2, Windows | Validate test URLs, build browser arguments safely, catch async errors | `fix/windows-shell-input` |
| 13 | P3 | Remove dead `decodeConfig` | `chore/remove-dead-config-decode` |
| 14 | P3 | Share the browser profile table | `refactor/browser-profiles` |
| 15 | P3 | Fix build and check script hygiene | `chore/script-hygiene` |
| 16 | P3 | Confirm or replace deprecated activation calls | `chore/activation-api` |
| 17 | P3 | Fix three collapsed Swift lines | `chore/tidy-collapsed-lines` |

## P1 tasks

### 1. Report real focus changes to the Rust core (macOS)

Branch: `fix/focus-state-sync`

Where: `apps/macos/Sources/DesktopImprovements/FocusService.swift:53`,
`:239-243`, `:308-318`, `:358-361`; `crates/di-core/src/focus.rs:127-130`,
`:177-243`.

What happens now:

- `currentFocused` changes only after this app activates a window
  (`FocusService.swift:310`).
- `di_focus_set_focused` runs only on that success path and on a failed retry
  (`:317`, `:360`). Normal clicks, Cmd-Tab, Dock clicks and apps launched
  by other means never reach the core.
- The event tap returns early on mouse-down when click-to-focus is off
  (`:239-243`), so the most common focus change is never observed.
- The core uses `focused` for same-window and same-app suppression, the
  stay-focused list and `next_deadline_ms` (`crates/di-core/src/focus.rs:177-250`);
  cooldowns depend on `last_activation`, which is set when an activation is
  chosen. A stale `focused` value weakens the Ardia popover fix and can make
  the engine activate a window that already has focus, or skip one it should
  not.

Change: push the window that actually has focus to the core whenever focus
changes outside this app's own activation. Observe the frontmost app and its
focused window (for example `NSWorkspace.didActivateApplicationNotification`
plus an `AXObserver` on the frontmost app for
`kAXFocusedWindowChangedNotification`), and sync after a mouse-down. Keep the
AX read off the event-tap callback so a slow app cannot hold up input. When
the frontmost app is this app or has no focused window, push `null` to clear
the core value.

Verify: add a focused-window log line if needed and run these cases on macOS:
hover a window that already has focus, click between two windows of one app,
Cmd-Tab to another app and hover back, click the Dock, turn click-to-focus on
and off. The same-app suppression case (a popover that must stay open) and
the cooldown case must behave the same as before.

### 2. Make silent focus match `FOCUS_RESEARCH.md` or drop it

Branch: `fix/focus-silent-path`

Where: `apps/macos/Sources/DesktopImprovements/FocusService.swift:560-600`;
`apps/macos/Sources/DesktopImprovements/WindowFocusSupport.swift:17-77`;
`apps/macos/Sources/DesktopImprovements/FocusSettingsView.swift:101-111`;
`docs/FOCUS_RESEARCH.md:32-43`.

What happens now:

- With `raise_window = false` and `focus_window = true`, `activate` always
  calls the private SkyLight path (`FocusService.swift:573-598`). There is no
  toggle, it is not labelled experimental, the result is not checked against
  the window that became key, and there is no `AXRaise` fallback when the
  symbols are missing or the call fails (`:589-597` logs only).
- `WindowFocusSupport.swift` resolves three private symbols at load
  (`:17-32`), uses fixed byte offsets and `usleep(10_000)` (`:36-77`), and
  returns a boolean that only reflects whether the calls returned success.
- `activate` returns `true` when it did nothing: when both toggles are off
  (`:574`), when the window is already focused (`:587`), and when the
  full-screen guard fires (`:564`). The caller then counts an activation,
  marks the window as focused and warps the pointer (`:308-313`), even though
  nothing happened.
- The Settings footer says macOS cannot focus a window silently
  (`FocusSettingsView.swift:110`), the opposite of what the code does.
  `FOCUS_RESEARCH.md:32-43` decided the public path stays the default and
  silent focus is opt-in and experimental with verification and an `AXRaise`
  fallback.

Change: either follow the written decision or adopt the private path
explicitly. For the written decision, restore the public activate and raise
path by default, add an opt-in experimental setting for silent focus, verify
that the target window became the focused window of its app before treating
the call as successful, and fall back to `AXRaise` on any failure. If you
prefer to keep the private path as the default, update `FOCUS_RESEARCH.md`
and the Settings text, and still add the verification and fallback. In both
cases return a result that separates "activated", "already there",
"skipped" and "failed" from `activate`, so callers do not increment counters
or warp the pointer on skipped work. Document the offsets in
`WindowFocusSupport.swift` if the code stays.

Verify: run with `raise_window = false, focus_window = true` and with both
toggles off. Check activations in General, pointer warping, the focus result
on an app with two windows, and behavior when the private symbols are
unavailable (for example a stub that makes symbol lookup fail).

### 3. Fix Wallpaper Previous so it walks the history

Branch: `fix/wallpaper-previous`

Where: `apps/macos/Sources/DesktopImprovements/WallpaperService.swift:162-166`,
`:620-642`.

What happens now: `previousWallpaper` passes `history[1]` to
`setWallpaper(_, remember: true)`. `setWallpaper` removes that path and
inserts it at index 0 (`:629-630`), which swaps the first two entries. The
next call picks the old current image again, so repeated Previous toggles
between two pictures instead of walking back. `remember: true` also overwrites
`manualChoices[lastSlot]` (`:637-640`), which changes what comes back after an
appearance or time switch while rotation is off (`:211-227`).

Change: keep the recency list stable while stepping back. Add a cursor or an
explicit history position so each Previous moves one entry older and stops at
the oldest entry, and keep Next (`chooseRandom`) as the action that starts a
new pick. Do not write a manual choice just for stepping back. Decide whether
a manual pick from the strip or the menu resets the cursor, and test both
rotation on and off.

Verify: with at least four history entries, press Previous three times and
confirm it walks entries 1, 2, 3 without reordering the strip until a new
picture is chosen. Toggle light and dark while rotation is off and confirm
the chosen manual picture is kept. Check the menu item is disabled when there
is nothing older.

### 4. Windows focus engine: report results and parse the action

Branch: `fix/windows-focus-core-sync`

Where: `apps/windows/DesktopImprovements/Services/FocusEngine.cs:100-131`,
`:158-183`; `apps/windows/DesktopImprovements/Interop/CoreInterop.cs:107`.

What happens now (read only, not run):

- `FocusEngine.Poll` looks for `"action":"activate"` with a substring check
  (`FocusEngine.cs:127`), so any change to JSON spacing breaks activation.
- `Activate` returns `void` (`:158`). The engine never calls
  `CoreInterop.FocusSetFocused` (declared at `CoreInterop.cs:107`), ignores
  whether `SetForegroundWindow` succeeded, and never sends the actual
  foreground window back to the core.
- The core records the activation and sets `focused` when it builds the
  action (`crates/di-core/src/focus.rs:252-256`). With no feedback, a failed
  Windows activation leaves the core thinking the target has focus, and the
  same-window check at `focus.rs:234` can then suppress every later attempt.
- The timer polls every 16 ms from construction (`FocusEngine.cs:85-87`) even
  when focus-follows-mouse is off or the window is hidden. The core ignores
  events while disabled, but the engine still calls `WindowFromPoint`,
  `GetAncestor`, `GetWindowThreadProcessId` and `GetWindowText` every tick.
- Click detection is a rising edge on `GetAsyncKeyState(VK_LBUTTON)`
  (`:117-119`), so a quick click between ticks can be missed.

Change: parse the returned JSON and read the `action` field. After
`Activate`, query the real foreground window, report it with
`FocusSetFocused`, and on failure report the unchanged foreground window so
the core can retry after its cooldown. Stop the timer while focus is disabled
or the window is not active. For click detection, move to a mouse hook or
another event source rather than polling the button state.

Verify: build on Windows first. Test hover on one and two windows of the same
app, failed foreground changes while another app holds the lock, clicks
shorter than one timer tick, turning focus off and on, and minimizing the
window to confirm polling stops.

### 5. Windows emoji hook: expand every shortcode form and reset the buffer

Branch: `fix/windows-emoji-hook`

Where: `apps/windows/DesktopImprovements/Services/EmojiExpander.cs:103-132`,
`:149-168`; `crates/di-core/src/emoji.rs:1-8`.

What happens now (read only, not run):

- The Rust core expands `:name:`, `::name::`, `:::name:::` and
  `::::name::::` (`crates/di-core/src/emoji.rs:1-8`). `EmojiExpander` runs
  `ExpandIfPossible` only when the typed text is `:` (`:126-129`), with the
  regex `:[A-Za-z0-9_+\-.]+:$` (`:152`). That regex matches a single-colon
  token that ends at the end of the buffer. It cannot match the completed
  `::check::`, `:::name:::` or `::::name::::` forms, and a single-colon name
  inside a colon run can match early.
- `ToUnicodeEx` uses `GetKeyboardLayout(GetCurrentThreadId())` (`:143-145`).
  The hook thread's layout is not necessarily the layout of the foreground
  app, so non-US layouts and shifted characters can be misread.
- The buffer only trims to 64 characters (`:122-125`). Backspace, Return, Tab,
  arrows, Escape, focus changes and mouse clicks do not clear or edit it, so
  stale text before the caret can produce wrong replacements.

Change: have the hook ask the core for the token under construction, or
mirror the core's token rules with one anchored regex that covers all four
colon forms and picks the longest match at the end of the buffer. Trigger on
the closing colon of the longest form. Use the foreground thread's keyboard
layout, and clear or shorten the buffer on boundary keys, focus changes and
clicks. If the clipboard action shares this path, keep it unchanged.

Verify: build on Windows first. Type each of the four forms, an unknown name,
a token in the middle of a sentence, after moving the caret, after Backspace,
after switching apps, and with a non-US layout.

## P2 tasks

### 6. Fix full-screen and popup geometry

Branch: `fix/focus-geometry`

Where: `apps/macos/Sources/DesktopImprovements/FocusService.swift:59`,
`:431-439`; `crates/di-core/src/window.rs:11-12`.

What happens now: `mainDisplaySize` is captured once at init
(`FocusService.swift:59`). The popup and full-screen guard compares layer
windows against `0.95` of the main display only (`:435-436`). A full-screen
overlay on a secondary display, a display whose resolution changed, or a
window on another screen can be classified against the wrong bounds. The
threshold is a literal while the Rust core names the same idea
(`MAXIMIZE_FRACTION` in `window.rs`).

Change: read the bounds of the display that contains the window, for example
with `CGDisplayBounds(CGMainDisplayID())` replaced by the matching
`NSScreen` or `CGGetDisplaysWithRect`, and name the coverage factor in
`Metrics` (or compare the window frame with its display's full frame). Keep
the full-screen skip in `activate` separate from geometry if task 2 changes
it.

Verify: test a full-screen app on a secondary display, a popup over a
full-screen window, and a display resolution change while the app is
running. Confirm a real menu or popover still blocks focus.

### 7. Separate carousel item kinds from display labels

Branch: `fix/wallpaper-carousel-actions`

Where: `apps/macos/Sources/DesktopImprovements/WallpaperPreview.swift:55-60`,
`:99`, `:110-123`; `apps/macos/Sources/DesktopImprovements/WallpaperSettingsView.swift:108-117`;
`apps/macos/Sources/DesktopImprovements/WallpaperService.swift:182-185`.

What happens now: `WallpaperCarouselItem` has only `path` and a display
`label` (`WallpaperPreview.swift:55-60`). Code tests the English label
strings to decide behavior: `item.label == "Current"` for the badge
(`:99`) and `item.label != "Current"` for the context menu (`:118`). The
"Next" item also gets "Remove from History", which is a no-op because Next
is only appended when it is not in history
(`WallpaperSettingsView.swift:113-117`), and the label separators are brittle
for future wording or localization.

Change: add a `kind` enum to the item (current, history offset, next), keep
the label as display-only text, and show "Remove from History" only for past
history entries that can actually be removed. Keep Reveal and Copy Path for
all items. Check whether removing the current item should be allowed; today
the current item has no remove action.

Verify: open the carousel, check every item's context menu and badge, remove
a past entry, and confirm the "Next" item has no remove action and the
strip updates.

### 8. Move remaining UI literals into `Metrics`

Branch: `chore/metrics-ui-tokens`

Where: `apps/macos/Sources/DesktopImprovements/Metrics.swift` and the sites
below. `Metrics.swift` already names shared sizes and timings; these values
still sit at their call sites:

| Site | Literal |
| --- | --- |
| `FocusSettingsView.swift:43-44`, `MenuBarView.swift:44-47` | warp center `0.5`; `Metrics.warpCenter` already exists |
| `FocusSettingsView.swift:54` | warp rounding `20` |
| `FocusSettingsView.swift:63`, `:72`, `:81` | slider ranges `0...100`, `0...300`, `0...1000` |
| `LayoutSettingsView.swift:27`, `:34`, `:54` | presets `[4, 8, 16]`, `[16, 24, 48]`, `[0, 8, 16]` |
| `LayoutSettingsView.swift:39` | edge margin `0...64` |
| `WallpaperSettingsView.swift:25` | rotation default `30` minutes |
| `WallpaperSettingsView.swift:254`, `:271`, `:284` | stepper ranges and steps |
| `BrowserSettingsView.swift:101`, `:261`, `:281` | `.snappy` with no named duration |
| `BrowserPicker.swift:132` | font size `13` semibold |
| `BrowserPicker.swift:139` | `Color.secondary.opacity(0.2)` |
| `WallpaperPreview.swift:95` | stroke width `2` |
| `AppState.swift:96`, `:114` | margin seed `8`, persist debounce `300` ms |
| `LoginItemManager.swift:116` | refresh delay `0.8` s |
| `FocusService.swift:435-436` | full-screen coverage `0.95` (also task 6) |

Change: add named tokens in `Metrics.swift` for tunable behavior and shared
styling, then replace the literals above. Keep a value inline only when it is
a one-off structural constant. Reuse `Metrics.warpCenter` for the warp
center. For the `.snappy` calls pick one duration and name the animation, or
leave the system default deliberately and say so in a comment. Single-use
domain values in Rust stay in Rust (`WindowConfig` defaults, `window.rs`
constants).

Verify: `./scripts/build-macos.sh`, then compare each pane in light and dark
mode. Check the warp toggle, sliders, browser animations and pointer
behavior are unchanged.

### 9. Reconcile the audit and README drift

Branch: `docs/audit-refresh`

Where:

- `README.md:23` says wallpaper keeps "the last three pictures plus the next
  one"; the history limit is 20 (`Metrics.swift:61`).
- `README.md:57-95` example TOML omits current fields: `[focus]` warp,
  raise and focus toggles and `stay_focused_bundle_ids`; `[emoji]` `gifs`;
  `[window]` `drift_tolerance` and `intentional_threshold`; `[wallpaper]`
  `switch_by = "solar"`, day and night times, coordinates, scaling, exclude
  patterns, minimum pixels, pause toggles, low battery percent and
  per-display settings. Either show the real default shape or mark the block
  as a partial example and link to `crates/di-core/src/config.rs`.
- `docs/UPSTREAM_AUDIT.md:64` says 35 tests; `cargo test --workspace` runs
  69 (65 core, 4 FFI).
- `docs/UI_AUDIT.md:68-69` says one deprecated activation call remains and
  is commented in the source. There are three call sites:
  `FocusService.swift:600`, `BrowserPicker.swift:256` and
  `SettingsWindowController.swift:26`. Check compiler deprecation warnings,
  then fix the code (task 16) or correct the note.
- `docs/UI_AUDIT.md:78` cites slider ranges of 2 to 30 pt drift; the Layout
  pane uses presets 4, 8 and 16 pt (`LayoutSettingsView.swift:27`) and a
  0 to 64 pt edge margin (`:39`).
- `docs/FOCUS_RESEARCH.md:32-43` describes silent focus as opt-in with
  verification and fallback; the code differs until task 2 lands.
- `docs/UI_AUDIT.md:70` says no force casts, TODOs, debug prints or unused
  `Metrics` tokens remain. The cast, print and `Metrics` parts match a grep
  check. `CoreBridge.swift:168-171` is a dead private method outside that
  sentence (task 13).

Change: update each statement to match the code at the time of the edit,
after the related code tasks land where needed. Keep line-number references
out of docs that will drift; refer to symbols or files.

Verify: search each changed number and range against the code. Run the test
command to confirm the count after any test changes.

### 10. Fix FFI safety contracts and NUL handling

Branch: `docs/ffi-safety-contracts`

Where: `crates/di-ffi/src/lib.rs:1-70`, `:180-208`;
`apps/macos/Sources/DICore/include/DICore.h:10-66`.

What happens now:

- Safety comments on pointer-taking functions repeat "Pointers must be valid
  for the duration of the call; nullable arguments are documented in the
  module header and DICore.h" (`lib.rs:63-65` and others). The module header
  does not list nullable arguments, and `DICore.h` only says outputs are
  owned by the caller and `last` may be NULL (`DICore.h:62`).
- `di_string_free` says pointers must be valid for the duration of the call
  (`lib.rs:37-39`). It actually requires a pointer returned by this library
  and must be called once, with NULL allowed; a pointer into unrelated memory
  must not be passed.
- `output()` uses `CString::new(value.into()).unwrap_or_default().into_raw()`
  (`lib.rs:31-33`). An interior NUL silently produces an empty string. JSON
  responses escape NUL, so the risk is limited to raw-text functions such as
  `di_emoji_expand`, but the failure is hidden rather than reported.
- State pointers: the entry points tolerate NULL for many calls, but the
  header does not say which ones return an error JSON or no-op.

Change: write the contract per function: which pointers may be NULL, what
happens when a state pointer is NULL, and when a returned pointer must be
freed. In `DICore.h`, document the same rules briefly next to each group and
keep symbols in sync with Rust. Replace `unwrap_or_default()` with an
explicit fallback per function (an error JSON for object results, a clear
empty value for raw text) or keep it with a debug assertion plus a comment
that inputs arrive through C strings and cannot contain NUL; the JSON path
escapes NUL either way. Add or extend the existing FFI tests for NULL
arguments and NUL behavior.

Verify: run `cargo test --workspace`, then
`cargo clippy --workspace --all-targets -- -D warnings`, then
`./scripts/check-macos.sh`. Compare symbol lists between
`crates/di-ffi/src/lib.rs` and `DICore.h`.

### 11. Windows: refresh the emoji preview and debounce saves

Branch: `fix/windows-ui-saves`

Where: `apps/windows/DesktopImprovements/MainWindow.xaml.cs:79-113`, `:148-168`;
compare `apps/macos/Sources/DesktopImprovements/AppState.swift:100-114`.

What happens now (read only, not run):

- `ApplyFromUi` copies `EmojiEnabled`, `EmojiSymbols` and `EmojiGifs` into
  the config but never calls `UpdateEmojiPreview` (`MainWindow.xaml.cs:79-113`,
  `:148-154`). Only a change to the sample text refreshes the preview (`:168`),
  so the preview stays stale after changing a toggle.
- Every keystroke and slider tick calls `ApplyFromUi`, which writes the TOML
  file (`:109`) and calls `LoginItem.Reconcile` (`:111`). Dragging a slider
  means a disk write per event.

Change: call `UpdateEmojiPreview` after emoji toggles change, or at the end
of `ApplyFromUi`. Coalesce config saves and login reconciliation with a short
timer, as the macOS `AppState.apply` does with its 300 ms debounce, while
still applying focus settings immediately. Update status text after the
debounced save.

Verify: build on Windows first. Toggle Symbols and Gifs and watch the preview
change at once; drag each slider and confirm the file is written after the
drag settles rather than on every tick; restart and confirm settings saved.

### 12. Windows: validate test URLs, build browser arguments safely, catch async errors

Branch: `fix/windows-shell-input`

Where: `apps/windows/DesktopImprovements/MainWindow.xaml.cs:199-223`;
`apps/windows/DesktopImprovements/Services/BrowserRouter.cs:13-27`.

What happens now (read only, not run):

- `OnOpenTestUrl` passes `TestUrl.Text` straight to `RouteTarget` and
  `BrowserRouter.Open` (`MainWindow.xaml.cs:199-207`) with no check that it
  is a URL or that it is non-empty.
- `BrowserRouter.Open` builds one argument string by interpolation
  (`BrowserRouter.cs:17-19`). Quotes or backslashes in the URL or profile
  name can change how the browser parses the arguments. Fallback
  `Process.Start` on an invalid string can throw (`:26`).
- `OnExpandClipboard` is `async void` (`MainWindow.xaml.cs:209`). A failure
  from the clipboard API or `GetTextAsync` is unhandled and can terminate
  the process.

Change: validate the test text as an absolute URL (or accept it as a search
term explicitly) and show an inline error. Use `ProcessStartInfo.ArgumentList`
instead of a single argument string so each argument is quoted by the
framework, and validate the profile value before passing it. Wrap
`OnExpandClipboard` in `try`/`catch` and report errors in the UI or status
text. Check whether browser paths from `RouteTarget` are expected to be
executables and handle missing files without throwing.

Verify: build on Windows first. Try empty text, a bare word, a URL with a
query string containing quotes and ampersands, a missing executable path,
and clipboard access failures.

## P3 tasks

### 13. Remove dead `decodeConfig`

Branch: `chore/remove-dead-config-decode`

Where: `apps/macos/Sources/DesktopImprovements/CoreBridge.swift:168-171`.

What happens now: the private static method has no callers. Delete it and
build. `docs/UI_AUDIT.md:70` can then stand as written for dead code, apart
from the debug print in `apps/macos/Smoke/CoreSmoke.swift:44`, which is the
smoke test's intended output.

Verify: `swift build` through `./scripts/build-macos.sh`; no behavior change
is expected.

### 14. Share the browser profile table

Branch: `refactor/browser-profiles`

Where: `apps/macos/Sources/DesktopImprovements/BrowserService.swift:266-297`.

What happens now: `profileStateURL(for:)` holds a seven-case switch for
Chromium profile directories, and `supportsProfiles` repeats the same seven
bundle IDs. Adding a browser means editing both lists and keeping them in
sync.

Change: keep one table that maps bundle ID to its `Local State` path (or
`nil`) and derive `supportsProfiles` from its keys. The behavior and the
seven supported IDs must not change.

Verify: open the browser picker for each supported browser and confirm the
profile submenu still appears; check an unsupported Chromium browser shows
no profiles. `./scripts/build-macos.sh` passes.

### 15. Fix build and check script hygiene

Branch: `chore/script-hygiene`

Where: `scripts/build-macos.sh:8-15`, `:31-46`;
`scripts/check-macos.sh:14-21`.

What happens now:

- The SDK selection loop in `build-macos.sh:12-14` takes the last match in
  bash's lexicographic glob order. If both `MacOSX26.10.sdk` and
  `MacOSX26.9.sdk` exist, `26.9` sorts last and the loop selects the older
  SDK. Sort by version and take the highest.
- `check-macos.sh:16-21` compiles the smoke test without the same `SDKROOT`
  choice. It works now because the smoke test imports no SwiftUI, but any
  future SwiftUI import would hit the Command Line Tools problem noted in
  `build-macos.sh:8-10`. Share the selection or comment why it is not needed.
- Both scripts write a fixed smoke binary at `${TMPDIR:-/tmp}/di-smoke`
  (`check-macos.sh:20-21`). Use a temporary directory with cleanup so two
  runs do not collide and the binary is not left behind.
- `build-macos.sh:33` and `:37` pass the signing keychain password as a
  command-line argument and carry a default value in the script. Treat it as
  a development convenience only, or read it from the environment without a
  default when missing.

Change: make these small script edits without changing build outputs or
signing requirements. Verify with `./scripts/check-macos.sh` and
`./scripts/build-macos.sh` on the current machine.

### 16. Confirm or replace deprecated activation calls

Branch: `chore/activation-api`

Where: `apps/macos/Sources/DesktopImprovements/FocusService.swift:600`,
`BrowserPicker.swift:256`, `SettingsWindowController.swift:26`.

What happens now: `Package.swift:40` targets macOS 14. The three activation
sites still pass `activateIgnoringOtherApps` / `ignoringOtherApps: true`.
`docs/UI_AUDIT.md:68-69` says one deprecated call remains and that it is
commented in the source, which does not match the three sites.

Change: check the Swift compiler warnings. Where the macOS 14 replacement
works, move to `NSApp.activate()` or the newer
`NSRunningApplication.activate` options. For any call that still needs the
old option (for example activation from an event tap), add a comment saying
why and update the audit line to the real count.

Verify: open Settings from the menu bar, open the browser picker while
Settings is open, and hover a background window with Accessibility granted.
The same window must come forward each time and the menu bar must change
correctly while Settings is open.

### 17. Fix three collapsed Swift lines

Branch: `chore/tidy-collapsed-lines`

Where: `AppState.swift:100`, `FocusService.swift:343`,
`WallpaperSettingsView.swift:108`.

What happens now: a brace and the first statement sit on the same line, with
no formatter configuration in the repository. This looks like a leftover
edit artifact and makes those functions harder to scan.

Change: split the declaration and the first statement onto separate lines
without changing logic. If a formatter is adopted later, keep that as a
separate decision.

Verify: `git diff --check` and `./scripts/build-macos.sh`; the diff is
whitespace only.

## Deferred checks that need other hardware or real input

- **Windows build and run.** The Windows shell was not compiled. After a
  Windows 11 machine with the .NET 8 SDK and Windows App SDK is available,
  build with `scripts/build-windows.ps1` and run the checks under tasks 4, 5,
  11 and 12. Until then those findings are from reading the code only.
- **Browser drag on `drag/modern-api`.** The drop target, drop indicator and
  reorder were checked with temporary pinned state because synthetic
  CGEvents do not start SwiftUI `.draggable`. Do a real mouse drag on
  `0fe7b39` to confirm the drop target covers the full row, reorder works,
  and the context menu still opens. Keep the branch unmerged until then.
- **Source-row dimming on `drag/modern-api`.** macOS 14 has no start or end
  callback for `.draggable`; `.onDragSessionUpdated` is macOS 26 only and
  untested here. Treat this as a separate decision rather than a pending
  fix.
- **Silent focus after task 2.** Re-test `raise_window = false,
  focus_window = true` with the fallback and verification in place, on a
  machine with an external display if possible, and keep the result in
  `FOCUS_RESEARCH.md`.

## Suggested order

1. Task 1 first: the core state is stale during normal use on macOS.
2. Tasks 3 and 7 next: both are small, local, and need no new permissions.
3. Task 2 after deciding the policy for the private focus path.
4. Tasks 6, 8, 9, 10 and 13 to 17 as cleanup batches.
5. Tasks 4, 5, 11 and 12 when a Windows build machine is available.
