//! Platform-neutral engine shared by the macOS (SwiftUI) and Windows (WinUI 3)
//! shells of Desktop Improvements.
//!
//! The crate deliberately knows nothing about AppKit, SwiftUI, WinUI or Win32.
//! It owns the decision logic that is easy to get wrong and easy to test:
//!
//! * [`focus`] – a low-latency focus-follows-mouse state machine (the AutoRaise
//!   behaviour, rebuilt around events instead of polling).
//! * [`browser`] – URL → browser routing rules (the Browserino behaviour).
//! * [`emoji`] – `:shortcode:` expansion (the Mojito behaviour).
//! * [`login`] – a self-healing plan for "launch at login" registration.
//! * [`config`] – the shared TOML configuration.

pub mod browser;
pub mod config;
pub mod emoji;
pub mod focus;
pub mod login;
pub mod matcher;
pub mod wallpaper;
pub mod window;

pub use config::Config;
