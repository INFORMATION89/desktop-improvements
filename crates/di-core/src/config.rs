//! Shared TOML configuration.
//!
//! One file is used by both shells:
//!
//! * macOS: `~/Library/Application Support/DesktopImprovements/config.toml`
//! * Windows: `%APPDATA%\DesktopImprovements\config.toml`

use serde::{Deserialize, Serialize};
use std::fmt;
use std::fs;
use std::path::{Path, PathBuf};

pub const APP_SUPPORT_DIR: &str = "DesktopImprovements";
pub const CONFIG_FILE: &str = "config.toml";

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(default)]
pub struct Config {
    pub focus: FocusConfig,
    pub browser: BrowserConfig,
    pub emoji: EmojiConfig,
    pub login: LoginConfig,
    pub window: WindowConfig,
    pub wallpaper: WallpaperConfig,
}

/// Focus-follows-mouse settings.
///
/// The names intentionally map to AutoRaise's options where they overlap, but
/// the timing model is event-driven: `settle_ms` is measured from the last
/// mouse event, not from a 50 ms polling tick.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct FocusConfig {
    pub enabled: bool,
    /// Extra delay after the pointer settles on a window before focusing it.
    pub delay_ms: u64,
    /// How long the pointer must be still before a window may be focused.
    pub settle_ms: u64,
    /// Minimum time between two activations of the same window.
    pub cooldown_ms: u64,
    pub require_mouse_stop: bool,
    /// Focus only when the pointer is clicked instead of on hover.
    pub click_to_focus: bool,
    /// Minimum pointer travel that counts as movement (0.0 = every event).
    pub mouse_delta: f64,
    /// Bundle ids, app names or window titles to ignore.
    pub ignore_apps: Vec<String>,
    /// Window-title patterns to ignore.
    pub ignore_titles: Vec<String>,
    /// Apps that must keep focus even when the pointer hovers elsewhere.
    pub stay_focused_bundle_ids: Vec<String>,
    /// Warp the pointer into the activated window (0.0 disables each axis).
    pub warp_x: f64,
    pub warp_y: f64,
    pub raise_window: bool,
    pub focus_window: bool,
    /// Experimental: focus the hovered window without raising the window.
    /// The shell falls back to raising the window when the private call fails.
    pub silent_focus: bool,
}

impl Default for FocusConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            delay_ms: 0,
            settle_ms: 16,
            cooldown_ms: 120,
            require_mouse_stop: true,
            click_to_focus: false,
            mouse_delta: 0.0,
            ignore_apps: Vec::new(),
            ignore_titles: Vec::new(),
            stay_focused_bundle_ids: Vec::new(),
            warp_x: 0.0,
            warp_y: 0.0,
            raise_window: true,
            focus_window: true,
            silent_focus: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct BrowserConfig {
    pub enabled: bool,
    /// Bundle id (macOS) or executable path (Windows) used when no rule matches.
    pub default_browser: Option<String>,
    pub rules: Vec<BrowserRule>,
}

impl Default for BrowserConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            default_browser: None,
            rules: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct BrowserRule {
    /// Glob or substring matched against the whole URL and its host.
    pub pattern: String,
    /// Bundle id, app name or executable path.
    pub browser: String,
    /// Optional browser profile name.
    pub profile: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct EmojiConfig {
    pub enabled: bool,
    /// Expand `::symbol::` in addition to `:emoji:`.
    pub symbols: bool,
    /// Expand `:::gif:::` when the shell has the matching asset.
    pub gifs: bool,
}

impl Default for EmojiConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            symbols: true,
            gifs: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(default)]
pub struct LoginConfig {
    pub launch_at_login: bool,
}

/// macOS Window Keeper settings.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct WindowConfig {
    pub enabled: bool,
    /// Pull windows back inside the screen's visible frame.
    pub keep_on_screen: bool,
    /// Snap a maximized window back when it drifts by a few points.
    pub preserve_maximized: bool,
    /// Drift below this many points is treated as accidental.
    pub drift_tolerance: f64,
    /// A change above this many points counts as intentional.
    pub intentional_threshold: f64,
    /// Extra margin inside the visible frame.
    pub edge_margin: f64,
    /// Gap between windows when arranging.
    pub gap: f64,
}

impl Default for WindowConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            keep_on_screen: true,
            preserve_maximized: true,
            drift_tolerance: 8.0,
            intentional_threshold: 24.0,
            edge_margin: 8.0,
            gap: 8.0,
        }
    }
}

/// Which wallpaper is shown: the light or the dark one.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SwitchBy {
    /// Follow the system appearance.
    Appearance,
    /// Use the configured day/night times.
    Time,
    /// Use sunrise and sunset for the configured coordinates.
    Solar,
}

/// macOS wallpaper settings. A source is either one picture or a folder.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct WallpaperConfig {
    pub enabled: bool,
    pub light: String,
    pub dark: String,
    pub switch_by: SwitchBy,
    /// Minutes after midnight when the light wallpaper starts.
    pub day_start_minutes: u32,
    /// Minutes after midnight when the dark wallpaper starts.
    pub night_start_minutes: u32,
    /// Where solar switching happens.
    pub latitude: f64,
    pub longitude: f64,
    /// Rotate through the folder every N minutes (0 = never).
    pub rotate_minutes: u32,
    /// How the picture is fitted to the screen.
    pub image_scaling: ImageScaling,
    /// Filename or path patterns to skip.
    pub exclude: Vec<String>,
    /// Skip images smaller than this many pixels on either side (0 = any).
    pub min_pixels: u32,
    /// Hold rotation while a full-screen app is in front.
    pub pause_on_fullscreen: bool,
    /// Hold rotation on battery below `low_battery_percent`.
    pub pause_on_low_battery: bool,
    pub low_battery_percent: u32,
    /// Saved snapshots of the settings above.
    pub collections: Vec<WallpaperCollection>,
    /// Use per-display sources below instead of one global pair.
    pub per_display: bool,
    pub displays: Vec<DisplayWallpaper>,
}

/// Overrides for one display, matched by its localized name.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DisplayWallpaper {
    pub name: String,
    pub light: String,
    pub dark: String,
    pub scaling: Option<ImageScaling>,
}

/// A named snapshot of the wallpaper settings, without other collections.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WallpaperCollection {
    pub name: String,
    pub light: String,
    pub dark: String,
    pub switch_by: SwitchBy,
    pub day_start_minutes: u32,
    pub night_start_minutes: u32,
    pub rotate_minutes: u32,
    pub image_scaling: ImageScaling,
    pub exclude: Vec<String>,
    pub min_pixels: u32,
}

impl WallpaperCollection {
    pub fn from_config(name: String, config: &WallpaperConfig) -> Self {
        Self {
            name,
            light: config.light.clone(),
            dark: config.dark.clone(),
            switch_by: config.switch_by,
            day_start_minutes: config.day_start_minutes,
            night_start_minutes: config.night_start_minutes,
            rotate_minutes: config.rotate_minutes,
            image_scaling: config.image_scaling,
            exclude: config.exclude.clone(),
            min_pixels: config.min_pixels,
        }
    }

    /// Restore this snapshot. `enabled` and `collections` are left alone.
    pub fn apply_to(&self, config: &mut WallpaperConfig) {
        config.light = self.light.clone();
        config.dark = self.dark.clone();
        config.switch_by = self.switch_by;
        config.day_start_minutes = self.day_start_minutes;
        config.night_start_minutes = self.night_start_minutes;
        config.rotate_minutes = self.rotate_minutes;
        config.image_scaling = self.image_scaling;
        config.exclude = self.exclude.clone();
        config.min_pixels = self.min_pixels;
    }
}

/// Mirrors the scaling choices in macOS Desktop settings.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ImageScaling {
    Fill,
    Fit,
    Stretch,
    Center,
}

impl Default for WallpaperConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            light: String::new(),
            dark: String::new(),
            switch_by: SwitchBy::Appearance,
            day_start_minutes: 7 * 60,
            night_start_minutes: 19 * 60,
            latitude: 0.0,
            longitude: 0.0,
            rotate_minutes: 0,
            image_scaling: ImageScaling::Fill,
            exclude: Vec::new(),
            min_pixels: 0,
            pause_on_fullscreen: true,
            pause_on_low_battery: true,
            low_battery_percent: 20,
            collections: Vec::new(),
            per_display: false,
            displays: Vec::new(),
        }
    }
}

#[derive(Debug)]
pub enum ConfigError {
    Io(std::io::Error),
    Parse(toml::de::Error),
    Serialize(toml::ser::Error),
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ConfigError::Io(e) => write!(f, "io error: {e}"),
            ConfigError::Parse(e) => write!(f, "invalid config: {e}"),
            ConfigError::Serialize(e) => write!(f, "could not serialize config: {e}"),
        }
    }
}

impl std::error::Error for ConfigError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            ConfigError::Io(e) => Some(e),
            ConfigError::Parse(e) => Some(e),
            ConfigError::Serialize(e) => Some(e),
        }
    }
}

impl From<std::io::Error> for ConfigError {
    fn from(value: std::io::Error) -> Self {
        Self::Io(value)
    }
}

impl From<toml::de::Error> for ConfigError {
    fn from(value: toml::de::Error) -> Self {
        Self::Parse(value)
    }
}

impl From<toml::ser::Error> for ConfigError {
    fn from(value: toml::ser::Error) -> Self {
        Self::Serialize(value)
    }
}

impl Config {
    pub fn from_toml_str(text: &str) -> Result<Self, ConfigError> {
        Ok(toml::from_str(text)?)
    }

    pub fn to_toml_string(&self) -> Result<String, ConfigError> {
        Ok(toml::to_string_pretty(self)?)
    }

    /// Load a config file, creating it with defaults when it does not exist.
    pub fn load(path: &Path) -> Result<Self, ConfigError> {
        match fs::read_to_string(path) {
            Ok(text) => Self::from_toml_str(&text),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                let config = Self::default();
                config.save(path)?;
                Ok(config)
            }
            Err(error) => Err(error.into()),
        }
    }

    pub fn save(&self, path: &Path) -> Result<(), ConfigError> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(path, self.to_toml_string()?)?;
        Ok(())
    }
}

pub fn default_config_path() -> PathBuf {
    #[cfg(target_os = "macos")]
    {
        if let Some(home) = std::env::var_os("HOME") {
            return PathBuf::from(home)
                .join("Library/Application Support")
                .join(APP_SUPPORT_DIR)
                .join(CONFIG_FILE);
        }
    }
    #[cfg(target_os = "windows")]
    {
        if let Some(appdata) = std::env::var_os("APPDATA") {
            return PathBuf::from(appdata)
                .join(APP_SUPPORT_DIR)
                .join(CONFIG_FILE);
        }
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        if let Some(xdg) = std::env::var_os("XDG_CONFIG_HOME") {
            return PathBuf::from(xdg)
                .join("desktop-improvements")
                .join(CONFIG_FILE);
        }
        if let Some(home) = std::env::var_os("HOME") {
            return PathBuf::from(home)
                .join(".config/desktop-improvements")
                .join(CONFIG_FILE);
        }
    }
    PathBuf::from(CONFIG_FILE)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn defaults_roundtrip_through_toml() {
        let config = Config::default();
        let text = config.to_toml_string().expect("serialize");
        let parsed = Config::from_toml_str(&text).expect("parse");
        assert_eq!(config, parsed);
    }

    #[test]
    fn missing_fields_fall_back_to_defaults() {
        let parsed = Config::from_toml_str("[focus]\nenabled = false\n").expect("parse");
        assert!(!parsed.focus.enabled);
        assert_eq!(parsed.focus.settle_ms, FocusConfig::default().settle_ms);
        assert!(!parsed.focus.silent_focus);
        assert!(parsed.emoji.enabled);
    }

    #[test]
    fn creates_default_file_when_missing() {
        let dir = std::env::temp_dir().join(format!("di-config-test-{}", std::process::id()));
        let path = dir.join("config.toml");
        let _ = fs::remove_dir_all(&dir);
        let config = Config::load(&path).expect("load");
        assert_eq!(config, Config::default());
        assert!(path.exists());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn collection_roundtrip() {
        let mut config = WallpaperConfig {
            enabled: true,
            light: "light".into(),
            dark: "dark".into(),
            rotate_minutes: 15,
            ..WallpaperConfig::default()
        };
        let collection = WallpaperCollection::from_config("Work".into(), &config);
        assert_eq!(collection.name, "Work");

        config.light = "other".into();
        config.rotate_minutes = 0;
        collection.apply_to(&mut config);

        assert_eq!(config.light, "light");
        assert_eq!(config.rotate_minutes, 15);
        assert!(
            config.enabled,
            "loading a collection must not disable the wallpaper"
        );
    }
}
