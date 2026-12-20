//! Wallpaper selection: light/dark slot, time-of-day switching and folder
//! rotation. The macOS shell only expands folders and calls
//! `NSWorkspace.setDesktopImageURL`.

use crate::config::{SwitchBy, WallpaperConfig};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum WallpaperSlot {
    Light,
    Dark,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WallpaperChoice {
    pub slot: WallpaperSlot,
    pub path: String,
    pub index: usize,
    /// Minutes until the next folder rotation (0 when rotation is off).
    pub next_rotation_minutes: u64,
}

const MINUTES_PER_DAY: u32 = 24 * 60;

/// Is `now` between the day start and the night start? Handles windows that
/// wrap past midnight (for example day 20:00 → night 06:00).
pub fn is_daytime(now: u32, day_start: u32, night_start: u32) -> bool {
    let now = now % MINUTES_PER_DAY;
    let day_start = day_start % MINUTES_PER_DAY;
    let night_start = night_start % MINUTES_PER_DAY;
    if day_start == night_start {
        return true;
    }
    if day_start < night_start {
        now >= day_start && now < night_start
    } else {
        now >= day_start || now < night_start
    }
}

pub fn active_slot(
    config: &WallpaperConfig,
    now_minutes: u32,
    is_dark: bool,
) -> WallpaperSlot {
    match config.switch_by {
        SwitchBy::Appearance => {
            if is_dark {
                WallpaperSlot::Dark
            } else {
                WallpaperSlot::Light
            }
        }
        SwitchBy::Time => {
            if is_daytime(
                now_minutes,
                config.day_start_minutes,
                config.night_start_minutes,
            ) {
                WallpaperSlot::Light
            } else {
                WallpaperSlot::Dark
            }
        }
    }
}

/// Pick the wallpaper to show.
///
/// `light_files` / `dark_files` are the expanded contents of each source (a
/// single picture or every image in a folder). When the active slot is empty,
/// the other slot is used as a fallback.
pub fn choose(
    config: &WallpaperConfig,
    now_minutes: u32,
    epoch_minutes: u64,
    is_dark: bool,
    light_files: &[String],
    dark_files: &[String],
) -> Option<WallpaperChoice> {
    if !config.enabled {
        return None;
    }

    let slot = active_slot(config, now_minutes, is_dark);
    let (primary, fallback) = match slot {
        WallpaperSlot::Light => (light_files, dark_files),
        WallpaperSlot::Dark => (dark_files, light_files),
    };
    let files = if primary.is_empty() { fallback } else { primary };
    if files.is_empty() {
        return None;
    }

    let tick = if config.rotate_minutes > 0 {
        epoch_minutes / config.rotate_minutes as u64
    } else {
        0
    };
    let index = if config.shuffle {
        (tick.wrapping_mul(2_654_435_761) as usize) % files.len()
    } else {
        (tick as usize) % files.len()
    };

    Some(WallpaperChoice {
        slot,
        path: files[index].clone(),
        index,
        next_rotation_minutes: config.rotate_minutes as u64,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn config() -> WallpaperConfig {
        WallpaperConfig {
            enabled: true,
            light: "/light".into(),
            dark: "/dark".into(),
            ..WallpaperConfig::default()
        }
    }

    fn files(names: &[&str]) -> Vec<String> {
        names.iter().map(|name| name.to_string()).collect()
    }

    #[test]
    fn daytime_handles_regular_and_wrapped_windows() {
        assert!(is_daytime(12 * 60, 7 * 60, 19 * 60));
        assert!(!is_daytime(20 * 60, 7 * 60, 19 * 60));
        // Night shift: day runs 20:00 → 06:00.
        assert!(is_daytime(22 * 60, 20 * 60, 6 * 60));
        assert!(is_daytime(2 * 60, 20 * 60, 6 * 60));
        assert!(!is_daytime(12 * 60, 20 * 60, 6 * 60));
    }

    #[test]
    fn appearance_picks_the_matching_slot() {
        let config = config();
        assert_eq!(active_slot(&config, 0, false), WallpaperSlot::Light);
        assert_eq!(active_slot(&config, 0, true), WallpaperSlot::Dark);
    }

    #[test]
    fn time_picks_the_matching_slot() {
        let config = WallpaperConfig {
            switch_by: SwitchBy::Time,
            day_start_minutes: 8 * 60,
            night_start_minutes: 20 * 60,
            ..config()
        };
        assert_eq!(active_slot(&config, 12 * 60, true), WallpaperSlot::Light);
        assert_eq!(active_slot(&config, 22 * 60, false), WallpaperSlot::Dark);
    }

    #[test]
    fn rotation_cycles_through_the_folder() {
        let config = WallpaperConfig {
            rotate_minutes: 30,
            ..config()
        };
        let light = files(&["a.png", "b.png", "c.png"]);
        let dark = files(&["d.png"]);

        let first = choose(&config, 0, 0, false, &light, &dark).expect("first");
        let second = choose(&config, 0, 30, false, &light, &dark).expect("second");
        let third = choose(&config, 0, 60, false, &light, &dark).expect("third");
        let fourth = choose(&config, 0, 90, false, &light, &dark).expect("fourth");

        assert_eq!(first.path, "a.png");
        assert_eq!(second.path, "b.png");
        assert_eq!(third.path, "c.png");
        assert_eq!(fourth.path, "a.png");
        assert_eq!(second.next_rotation_minutes, 30);
    }

    #[test]
    fn shuffle_is_deterministic_and_spread_out() {
        let config = WallpaperConfig {
            rotate_minutes: 10,
            shuffle: true,
            ..config()
        };
        let light = files(&["a.png", "b.png", "c.png", "d.png"]);
        let a = choose(&config, 0, 10, false, &light, &[]).expect("a");
        let b = choose(&config, 0, 10, false, &light, &[]).expect("b");
        assert_eq!(a.path, b.path);
        // Consecutive ticks pick different images.
        let next = choose(&config, 0, 20, false, &light, &[]).expect("next");
        assert_ne!(a.path, next.path);
    }

    #[test]
    fn empty_slot_falls_back_to_the_other() {
        let config = config();
        let dark = files(&["night.png"]);
        let choice = choose(&config, 0, 0, false, &[], &dark).expect("fallback");
        assert_eq!(choice.path, "night.png");
    }

    #[test]
    fn disabled_or_empty_is_none() {
        let mut config = config();
        assert_eq!(choose(&config, 0, 0, false, &[], &[]), None);
        config.enabled = false;
        assert_eq!(
            choose(&config, 0, 0, false, &files(&["a.png"]), &[]),
            None
        );
    }
}
