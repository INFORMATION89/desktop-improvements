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

pub fn active_slot(config: &WallpaperConfig, now_minutes: u32, is_dark: bool) -> WallpaperSlot {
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
        // The shell replaces these with computed sunrise/sunset times; the
        // stored times are the fallback.
        SwitchBy::Solar => {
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
/// the other slot is used as a fallback. With rotation enabled, `seed` and the
/// rotation tick pick a random image: the same tick always shows the same one,
/// and each new tick (or launch) picks another.
pub fn choose(
    config: &WallpaperConfig,
    now_minutes: u32,
    epoch_minutes: u64,
    is_dark: bool,
    light_files: &[String],
    dark_files: &[String],
    seed: u64,
) -> Option<WallpaperChoice> {
    if !config.enabled {
        return None;
    }

    let slot = active_slot(config, now_minutes, is_dark);
    let (primary, fallback) = match slot {
        WallpaperSlot::Light => (light_files, dark_files),
        WallpaperSlot::Dark => (dark_files, light_files),
    };
    let files = if primary.is_empty() {
        fallback
    } else {
        primary
    };
    if files.is_empty() {
        return None;
    }

    let tick = if config.rotate_minutes > 0 {
        epoch_minutes / config.rotate_minutes as u64
    } else {
        0
    };
    let index = if config.rotate_minutes > 0 {
        random_index(tick, seed, files.len())
    } else {
        0
    };

    Some(WallpaperChoice {
        slot,
        path: files[index].clone(),
        index,
        next_rotation_minutes: config.rotate_minutes as u64,
    })
}

/// Sunrise and sunset in minutes after local midnight.
///
/// Standard solar-position approximation (NOAA style), accurate to a few
/// minutes. Returns `None` at polar latitudes on days with no sunrise or
/// sunset, and for `day_of_year` outside 1...366.
pub fn solar_minutes(
    latitude: f64,
    longitude: f64,
    day_of_year: u32,
    utc_offset_minutes: i32,
) -> Option<(u32, u32)> {
    if !(1..=366).contains(&day_of_year) || !(-90.0..=90.0).contains(&latitude) {
        return None;
    }

    let day = day_of_year as f64;
    let declination = 23.44_f64.to_radians() * ((360.0 / 365.0) * (day - 81.0)).to_radians().sin();
    let latitude = latitude.to_radians();

    let cos_hour_angle = (-0.83_f64.to_radians().sin() - latitude.sin() * declination.sin())
        / (latitude.cos() * declination.cos());
    if !(-1.0..=1.0).contains(&cos_hour_angle) {
        return None;
    }
    let hour_angle = cos_hour_angle.acos().to_degrees();

    // Equation of time, in minutes.
    let b = (360.0 / 364.0) * (day - 81.0) * std::f64::consts::PI / 180.0;
    let equation_of_time = 9.87 * (2.0 * b).sin() - 7.53 * b.cos() - 1.5 * b.sin();
    let solar_noon = 720.0 - 4.0 * longitude - equation_of_time + utc_offset_minutes as f64;

    let wrap = |minutes: f64| -> u32 { (minutes.rem_euclid(1440.0).round() as u32) % 1440 };
    Some((
        wrap(solar_noon - 4.0 * hour_angle),
        wrap(solar_noon + 4.0 * hour_angle),
    ))
}

/// Drop files matching any exclude pattern (globs or substrings).
pub fn filter_files(files: &[String], exclude: &[String]) -> Vec<String> {
    files
        .iter()
        .filter(|file| {
            !exclude
                .iter()
                .any(|pattern| crate::matcher::matches(pattern, file))
        })
        .cloned()
        .collect()
}

/// SplitMix64-style mix: deterministic for one (tick, seed), spread across len.
fn random_index(tick: u64, seed: u64, len: usize) -> usize {
    if len <= 1 {
        return 0;
    }
    let mut mixed = tick
        .wrapping_add(seed)
        .wrapping_mul(6_364_136_223_846_793_005)
        .wrapping_add(1_442_695_040_888_963_407);
    mixed ^= mixed >> 33;
    mixed = mixed.wrapping_mul(0xff51_afd7_ed55_8ccd);
    mixed ^= mixed >> 33;
    (mixed as usize) % len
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
    fn rotation_is_stable_within_a_tick_and_varies_between_ticks() {
        let config = WallpaperConfig {
            rotate_minutes: 30,
            ..config()
        };
        let light = files(&["a.png", "b.png", "c.png", "d.png", "e.png"]);

        let first = choose(&config, 0, 30, false, &light, &[], 7).expect("first");
        let same = choose(&config, 0, 30, false, &light, &[], 7).expect("same");
        assert_eq!(first.path, same.path);
        assert_eq!(first.next_rotation_minutes, 30);

        let mut seen = std::collections::HashSet::new();
        for tick in 0..20 {
            let choice = choose(&config, 0, tick * 30, false, &light, &[], 7).expect("choice");
            seen.insert(choice.path);
        }
        assert!(seen.len() > 1, "rotation should vary between ticks");
    }

    #[test]
    fn rotation_varies_with_the_seed() {
        let config = WallpaperConfig {
            rotate_minutes: 30,
            ..config()
        };
        let light = files(&["a.png", "b.png", "c.png", "d.png", "e.png"]);
        let mut seen = std::collections::HashSet::new();
        for seed in 0..20 {
            let choice = choose(&config, 0, 0, false, &light, &[], seed).expect("choice");
            seen.insert(choice.path);
        }
        assert!(seen.len() > 1, "rotation should vary with the seed");
    }

    #[test]
    fn empty_slot_falls_back_to_the_other() {
        let config = config();
        let dark = files(&["night.png"]);
        let choice = choose(&config, 0, 0, false, &[], &dark, 0).expect("fallback");
        assert_eq!(choice.path, "night.png");
    }

    #[test]
    fn solar_day_is_longer_in_summer() {
        // Mexico City (UTC-6): ~13 h in June, ~11 h in December.
        let (summer_rise, summer_set) = solar_minutes(19.43, -99.13, 172, -360).expect("summer");
        assert!(summer_rise < summer_set);
        assert!(summer_set - summer_rise > 12 * 60);

        let (winter_rise, winter_set) = solar_minutes(19.43, -99.13, 355, -360).expect("winter");
        assert!(winter_set - winter_rise < 12 * 60);
    }

    #[test]
    fn solar_is_about_twelve_hours_at_the_equator() {
        let (rise, set) = solar_minutes(0.0, 0.0, 80, 0).expect("equator");
        let length = (set as i32 - rise as i32).unsigned_abs();
        assert!((11 * 60..=13 * 60).contains(&length));
    }

    #[test]
    fn solar_rejects_polar_day_and_bad_input() {
        assert_eq!(solar_minutes(80.0, 0.0, 172, 0), None);
        assert_eq!(solar_minutes(0.0, 0.0, 0, 0), None);
    }

    #[test]
    fn excludes_matching_files() {
        let all = files(&["a.png", "private-1.jpg", "b.png"]);
        let kept = filter_files(&all, &["private-*".to_string()]);
        assert_eq!(kept, files(&["a.png", "b.png"]));
        assert_eq!(filter_files(&all, &[]), all);
    }

    #[test]
    fn disabled_or_empty_is_none() {
        let mut config = config();
        assert_eq!(choose(&config, 0, 0, false, &[], &[], 0), None);
        config.enabled = false;
        assert_eq!(
            choose(&config, 0, 0, false, &files(&["a.png"]), &[], 0),
            None
        );
    }
}
