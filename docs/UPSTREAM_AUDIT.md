# Upstream bug audit

Reviewed the open and recently closed issues of the three projects this app
integrates. Only issues that could affect our implementation are listed.

## 1. Focus / window raising (AutoRaise)

Fixed here:

| Upstream | Problem | Our fix |
| --- | --- | --- |
| #232 | "Enable at launch" never works | Desired-state login reconciliation, including stale-path repair (`login.rs`, `LoginItemManager.swift`) |
| #295 | Window under the pointer is raised after switching spaces | Space changes are observed and focus is suppressed for 250 ms |
| #155, #251 | Password fields / unresponsive apps | Activation is skipped while secure input is active, AX calls have a 0.25 s messaging timeout, and keystrokes are never buffered in secure fields |
| #241 | Closing a window takes a couple of tries | Pending activations are cancelled on mouse-down and the cooldown prevents immediate re-focus |
| #248 | Refocus on click instead of mouse movement | `click_to_focus` mode: hovering only tracks, clicking activates |
| #238, #214, #131, #303 | Window still raises with "raise" disabled | App activation is skipped when Raise is off. macOS can still raise a window when it receives keyboard focus, which the UI now explains |

Worth doing later:

- #292 – Quick Look previews invisible to AX hit-testing. We hit-test with
  `CGWindowList`, so previews should be visible, but this needs a real check.
- #271 – avoid focusing a window that would make the current one disappear.
- #304 – windows of "install as app" artifacts not raised. Related to windows
  that live at a non-zero window layer or expose no AX windows.

## 2. Browser routing (Browserino)

Fixed here:

| Upstream | Problem | Our fix |
| --- | --- | --- |
| #24 | Some browsers do not appear in the list | Handlers are queried for both `http` and `https` |
| #39 | The same browser shows up twice | Results are deduplicated by bundle id |
| #51 | Rules settings crash when the target app is missing | An unknown bundle id is kept in the picker and opening falls back to the system default |
| #4 | Chrome profile support | A rule's profile is passed as `--profile-directory` for Chromium browsers |

Known gaps:

- #45 – several URLs opened in quick succession. We call `NSWorkspace` once per
  URL; verify with a stress test before adding batching.
- #58 – `ASWebAuthenticationSession` login flows can break when a link is
  routed away from the default browser.
- #62 – stripping tracking parameters is not implemented.
- #36 – non-browser URL handlers appear in the browser list.

## 3. Emoji shortcodes (Mojito)

Reviewed:

- #164, #142 – input lag. Our key tap does constant-time work per keystroke and
  only runs the token regex when `:` is typed.
- #230 – excessive transparency is a UI issue in the picker, which we do not
  have.
- #143 – ASCII emoji art is not implemented; it would be a fourth shortcode
  table.
- #263 – GIF search needs a provider account; we only expand local assets.

Additional guard: secure input fields are never buffered (password managers,
login prompts, lock screens).

## Verification

- `cargo test --workspace` – 35 tests.
- `./scripts/build-macos.sh` – app builds and launches.
- The upstream findings are from public issue trackers, not from running the
  original apps.
