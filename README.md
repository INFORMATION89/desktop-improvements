# Desktop Improvements

One small desktop utility for macOS and Windows that combines three open-source tools and fixes two long-standing AutoRaise problems.

**Status:** built from source. There is no packaged release yet.

## What it does

| Upstream | What it does | What this project keeps |
| --- | --- | --- |
| [Browserino](https://github.com/AlexStrNik/Browserino) | Tiny browser selector for macOS | URL → browser routing rules |
| [Mojito](https://github.com/wr/mojito) | Type `:emoji:` shortcodes anywhere on macOS | Shortcode expansion engine |
| [AutoRaise](https://github.com/sbmpost/AutoRaise) | Raises and focuses the window under the pointer | Focus-follows-mouse, rebuilt to react to events |

It fixes two AutoRaise problems:

- **Launch at login now works.** The app checks its login registration on every launch and every settings change. It compares the registered bundle path with the running bundle, replaces a stale entry, opens Login Items when approval is pending and shows failures in the UI. Windows does the same with `HKCU\...\Run`.
- **Focus changes quickly.** A listen-only event tap feeds pointer movement into the Rust state machine instead of a 50 ms polling loop. It activates a window once, waits a 16 ms settle time and a cooldown, then sleeps until the next deadline. AX window lists are cached per process and matched by `CGWindowID` when possible. Details are in [docs/AUTORAISE-FIXES.md](docs/AUTORAISE-FIXES.md).

## Try it

### macOS

Needs Rust and either Xcode or the Command Line Tools. With only the Command Line Tools, the build script picks the newest macOS 26.x SDK, because the newest SDK needs Xcode's SwiftUI macro plugin and 26.x doesn't, while still providing Liquid Glass for native SwiftUI controls.

```bash
./scripts/build-macos.sh
open "dist/Desktop Improvements.app"
```

On first run, grant **Accessibility** and **Input Monitoring** in System Settings, then turn on focus from the menu bar item.

### Windows

Needs Rust (MSVC), the .NET 8 SDK and the Windows App SDK.

```powershell
.\scripts\build-windows.ps1
```

## Use

### Configuration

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

### Permissions

- **Accessibility:** needed to raise and focus windows and to expand shortcodes.
- **Input Monitoring:** needed for the listen-only event taps.
- macOS may also ask you to approve the login item in System Settings → General → Login Items.

## Platforms

macOS, with a SwiftUI interface, and Windows, with a WinUI 3 interface. Both share one Rust core.

## Development

The Rust core makes every decision that is easy to get wrong and easy to test: timing, routing, matching and login-item repair. The platform shells only do platform I/O, such as event taps, Accessibility, the registry, `SMAppService` and the SwiftUI or WinUI interface.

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

Test and build the shared core:

```bash
export PATH="$HOME/.cargo/bin:$PATH"
cargo test --workspace
cargo build --release -p di-ffi
```

Fast macOS checks without building the UI (Rust tests and a Swift FFI smoke test):

```bash
./scripts/check-macos.sh
```

[AGENTS.md](AGENTS.md) has the rules for agents working in this repo.

## License

GPL-3.0-only. This is an independent reimplementation inspired by the three upstream projects; see [THIRD_PARTY.md](THIRD_PARTY.md).
