# Desktop Improvements

One small desktop utility that combines three open-source tools and fixes two
long-standing AutoRaise annoyances:

| Upstream | What it does | What this project keeps |
| --- | --- | --- |
| [Browserino](https://github.com/AlexStrNik/Browserino) | Tiny browser selector for macOS | URL → browser routing rules |
| [Mojito](https://github.com/wr/mojito) | Type `:emoji:` shortcodes anywhere on macOS | Shortcode expansion engine |
| [AutoRaise](https://github.com/sbmpost/AutoRaise) | Raises/focuses the window under the pointer | Focus-follows-mouse, rebuilt event-driven |

The shared logic is **Rust**; the interface is native on each platform:
**SwiftUI** on macOS and **WinUI 3** on Windows.

## The AutoRaise fixes

**1. It does not start at login even when "launch at login" is on.**
Registration is now reconciled as *desired state* on every launch and every
settings change instead of being a one-shot checkbox: the registered bundle
path is compared with the running bundle and a stale entry is replaced, a
pending approval deep-links into Login Items, and failures surface in the UI.
Windows does the equivalent with `HKCU\...\Run`.

**2. Changing focus takes far too long.**
The focus engine is event-driven rather than a 50 ms polling loop. A
listen-only event tap feeds pointer movement into the Rust state machine, which
activates a window once, applies a 16 ms settle time and a cooldown, and asks
the shell to sleep until the next deadline. AX window lists are cached per
process and matched by `CGWindowID` when possible. See
[docs/AUTORAISE-FIXES.md](docs/AUTORAISE-FIXES.md).

## Architecture

```
┌────────────────────────────────┐   ┌──────────────────────────────────┐
│ macOS shell (SwiftUI)          │   │ Windows shell (WinUI 3 / C#)      │
│ FocusService  EmojiService     │   │ FocusEngine   EmojiExpander      │
│ LoginItemManager  BrowserSvc   │   │ LoginItem     BrowserRouter      │
└───────────────┬────────────────┘   └────────────────┬─────────────────┘
                │ C ABI (di-ffi)                      │ P/Invoke
                └──────────────────┬──────────────────┘
                                   ▼
                    ┌──────────────────────────────┐
                    │ di-core (Rust)               │
                    │ focus · browser · emoji      │
                    │ login · config · matcher     │
                    └──────────────────────────────┘
```

The Rust core owns every decision that is easy to get wrong and easy to test
(timing, routing, matching, login-item repair). The shells only do platform
I/O: event taps, Accessibility, registry, `SMAppService`, SwiftUI/WinUI.

## Layout

```
desktop-improvements/
├── Cargo.toml                 Rust workspace
├── crates/
│   ├── di-core/               shared engine + tests
│   └── di-ffi/                C ABI (staticlib + cdylib)
├── apps/
│   ├── macos/                 SwiftUI app (SwiftPM)
│   │   ├── Sources/DICore/    C header + SwiftPM shim
│   │   ├── Sources/DesktopImprovements/
│   │   └── Smoke/             no-Xcode FFI smoke test
│   └── windows/DesktopImprovements/  WinUI 3 app
├── docs/AUTORAISE-FIXES.md
├── scripts/
└── THIRD_PARTY.md
```

## Build

### Shared core

```bash
export PATH="$HOME/.cargo/bin:$PATH"
cargo test --workspace
cargo build --release -p di-ffi
```

### macOS

Requires Rust and Xcode **or** the Command Line Tools. With only the Command
Line Tools, the build script selects the newest macOS 26.x SDK automatically:
the newest SDK needs Xcode's SwiftUI macro plugin, while 26.x does not and still
provides Liquid Glass for native SwiftUI controls.

```bash
./scripts/build-macos.sh
open "dist/Desktop Improvements.app"
```

On first run grant **Accessibility** and **Input Monitoring** in System
Settings, then enable focus from the menu bar item.

Fast checks without building the UI:

```bash
./scripts/check-macos.sh   # Rust tests + Swift FFI smoke test
```

### Windows

Requires Rust (MSVC), .NET 8 SDK and the Windows App SDK.

```powershell
.\scripts\build-windows.ps1
```

## Configuration

One TOML file is shared by both apps:

- macOS: `~/Library/Application Support/DesktopImprovements/config.toml`
- Windows: `%APPDATA%\DesktopImprovements\config.toml`

```toml
[focus]
enabled = true
settle_ms = 16      # pointer must rest this long
delay_ms = 0
cooldown_ms = 120
require_mouse_stop = true
click_to_focus = false
ignore_apps = ["IntelliJ IDEA"]
ignore_titles = ["window"]

[browser]
enabled = true
default_browser = "com.apple.Safari"
[[browser.rules]]
pattern = "github.com"
browser = "com.google.Chrome"

[emoji]
enabled = true
symbols = true

[login]
launch_at_login = true
```

## Permissions

- **Accessibility** – required to raise/focus windows and to expand shortcodes.
- **Input Monitoring** – required for the listen-only event taps.
- macOS may additionally ask for approval for the login item in System
  Settings → General → Login Items.

## License

GPL-3.0-only. This is an independent reimplementation inspired by the three
upstream projects; see [THIRD_PARTY.md](THIRD_PARTY.md).
