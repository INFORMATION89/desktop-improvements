//! C ABI for the Desktop Improvements core.
//!
//! Every function that returns `char *` transfers ownership to the caller,
//! which must release it with [`di_string_free`]. Opaque state objects are
//! created and destroyed by their matching `_new` / `_free` functions.
//!
//! The header consumed by Swift and C# lives in
//! `apps/macos/Sources/DICore/include/DICore.h`; keep the two in sync.

use di_core::browser::{route, BrowserRule};
use di_core::config::{Config, FocusConfig, WallpaperConfig, WindowConfig};
use di_core::emoji::{expand, EmojiOptions};
use di_core::focus::{FocusAction, FocusState, Point, WindowInfo};
use di_core::login::{plan, LoginStatus};
use di_core::wallpaper::choose as choose_wallpaper;
use di_core::window::{arrange, Rect, WindowDecision, WindowKeeper};
use serde_json::json;
use std::ffi::{c_char, CStr, CString};
use std::path::PathBuf;

fn input(pointer: *const c_char) -> Option<String> {
    if pointer.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(pointer) }
        .to_str()
        .ok()
        .map(str::to_owned)
}

fn output(value: impl Into<String>) -> *mut c_char {
    CString::new(value.into()).unwrap_or_default().into_raw()
}

/// Release a string returned by this library.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_string_free(pointer: *mut c_char) {
    if !pointer.is_null() {
        unsafe { drop(CString::from_raw(pointer)) };
    }
}

#[no_mangle]
pub extern "C" fn di_version() -> *mut c_char {
    output(env!("CARGO_PKG_VERSION"))
}

// ---------------------------------------------------------------------------
// Config
// ---------------------------------------------------------------------------

#[no_mangle]
pub extern "C" fn di_config_default_json() -> *mut c_char {
    output(serde_json::to_string(&Config::default()).unwrap_or_else(|_| "{}".into()))
}

/// Load (or create) the config at `path`. Returns
/// `{"ok":true,"path":"…","config":{…}}` or `{"ok":false,"error":"…"}`.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_config_load_json(path: *const c_char) -> *mut c_char {
    let Some(path) = input(path) else {
        return output(json!({"ok": false, "error": "invalid path"}).to_string());
    };
    let path = PathBuf::from(path);
    match Config::load(&path) {
        Ok(config) => output(
            json!({"ok": true, "path": path.display().to_string(), "config": config}).to_string(),
        ),
        Err(error) => output(json!({"ok": false, "error": error.to_string()}).to_string()),
    }
}

/// Persist a JSON config as TOML. Returns `{"ok":true}` or `{"ok":false,…}`.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_config_save(
    path: *const c_char,
    config_json: *const c_char,
) -> *mut c_char {
    let (Some(path), Some(config_json)) = (input(path), input(config_json)) else {
        return output(json!({"ok": false, "error": "invalid arguments"}).to_string());
    };
    match serde_json::from_str::<Config>(&config_json) {
        Ok(config) => match config.save(&PathBuf::from(path)) {
            Ok(()) => output(json!({"ok": true}).to_string()),
            Err(error) => output(json!({"ok": false, "error": error.to_string()}).to_string()),
        },
        Err(error) => output(json!({"ok": false, "error": error.to_string()}).to_string()),
    }
}

// ---------------------------------------------------------------------------
// Focus engine
// ---------------------------------------------------------------------------

/// Opaque handle mirroring the C declaration `typedef struct DiFocus DiFocus;`.
pub struct DiFocus {
    state: FocusState,
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_new(config_json: *const c_char) -> *mut DiFocus {
    let config = input(config_json)
        .and_then(|text| serde_json::from_str::<FocusConfig>(&text).ok())
        .unwrap_or_default();
    Box::into_raw(Box::new(DiFocus {
        state: FocusState::new(config),
    }))
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_free(state: *mut DiFocus) {
    if !state.is_null() {
        unsafe { drop(Box::from_raw(state)) };
    }
}

fn hit_window(hit_json: *const c_char) -> Option<WindowInfo> {
    let text = input(hit_json)?;
    if text.is_empty() || text == "null" {
        return None;
    }
    serde_json::from_str(&text).ok()
}

fn action_json(action: FocusAction) -> *mut c_char {
    output(serde_json::to_string(&action).unwrap_or_else(|_| "{\"action\":\"none\"}".into()))
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_mouse_move(
    state: *mut DiFocus,
    x: f64,
    y: f64,
    now_ms: u64,
    hit_json: *const c_char,
) -> *mut c_char {
    let hit = hit_window(hit_json);
    let Some(state) = (unsafe { state.as_mut() }) else {
        return action_json(FocusAction::None);
    };
    action_json(
        state
            .state
            .on_mouse_move(Point { x, y }, now_ms, hit.as_ref()),
    )
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_tick(
    state: *mut DiFocus,
    now_ms: u64,
    hit_json: *const c_char,
) -> *mut c_char {
    let hit = hit_window(hit_json);
    let Some(state) = (unsafe { state.as_mut() }) else {
        return action_json(FocusAction::None);
    };
    action_json(state.state.on_tick(now_ms, hit.as_ref()))
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_mouse_down(
    state: *mut DiFocus,
    now_ms: u64,
    hit_json: *const c_char,
) -> *mut c_char {
    let hit = hit_window(hit_json);
    let Some(state) = (unsafe { state.as_mut() }) else {
        return action_json(FocusAction::None);
    };
    action_json(state.state.on_mouse_down(now_ms, hit.as_ref()))
}

/// The shell tells us which window really has focus.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_set_focused(state: *mut DiFocus, hit_json: *const c_char) {
    let hit = hit_window(hit_json);
    if let Some(state) = unsafe { state.as_mut() } {
        state.state.on_focus_changed(hit);
    }
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_set_suppressed(state: *mut DiFocus, suppressed: bool) {
    if let Some(state) = unsafe { state.as_mut() } {
        state.state.set_suppressed(suppressed);
    }
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_set_config(state: *mut DiFocus, config_json: *const c_char) {
    let config = input(config_json)
        .and_then(|text| serde_json::from_str::<FocusConfig>(&text).ok())
        .unwrap_or_default();
    if let Some(state) = unsafe { state.as_mut() } {
        state.state.set_config(config);
    }
}

/// Milliseconds until the next decision could change, or -1 for "no timer".
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_focus_next_deadline(state: *mut DiFocus, now_ms: u64) -> i64 {
    let Some(state) = (unsafe { state.as_ref() }) else {
        return -1;
    };
    match state.state.next_deadline_ms(now_ms) {
        Some(deadline) => deadline as i64,
        None => -1,
    }
}

// ---------------------------------------------------------------------------
// Emoji shortcodes
// ---------------------------------------------------------------------------

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_emoji_expand(
    text: *const c_char,
    symbols: bool,
    gifs: bool,
) -> *mut c_char {
    let text = input(text).unwrap_or_default();
    output(expand(&text, EmojiOptions { symbols, gifs }))
}

// ---------------------------------------------------------------------------
// Browser routing
// ---------------------------------------------------------------------------

/// Returns a `BrowserTarget` JSON object or `null`.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_browser_route(
    url: *const c_char,
    rules_json: *const c_char,
    default_browser: *const c_char,
) -> *mut c_char {
    let url = input(url).unwrap_or_default();
    let rules: Vec<BrowserRule> = input(rules_json)
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();
    let default = input(default_browser);
    let target = route(&url, &rules, default.as_deref());
    output(serde_json::to_string(&target).unwrap_or_else(|_| "null".into()))
}

// ---------------------------------------------------------------------------
// Window keeper (macOS)
// ---------------------------------------------------------------------------

pub struct DiWindowKeeper {
    inner: WindowKeeper,
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_window_keeper_new(config_json: *const c_char) -> *mut DiWindowKeeper {
    let config = input(config_json)
        .and_then(|text| serde_json::from_str::<WindowConfig>(&text).ok())
        .unwrap_or_default();
    Box::into_raw(Box::new(DiWindowKeeper {
        inner: WindowKeeper::new(config),
    }))
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_window_keeper_free(state: *mut DiWindowKeeper) {
    if !state.is_null() {
        unsafe { drop(Box::from_raw(state)) };
    }
}

#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_window_keeper_set_config(
    state: *mut DiWindowKeeper,
    config_json: *const c_char,
) {
    let config = input(config_json)
        .and_then(|text| serde_json::from_str::<WindowConfig>(&text).ok())
        .unwrap_or_default();
    if let Some(state) = unsafe { state.as_mut() } {
        state.inner.set_config(config);
    }
}

/// Returns `{"decision":"keep"}`, `{"decision":"snap","frame":{…}}` or
/// `{"decision":"clamp","frame":{…}}`.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_window_keeper_observe(
    state: *mut DiWindowKeeper,
    frame_json: *const c_char,
    visible_json: *const c_char,
) -> *mut c_char {
    let frame = input(frame_json).and_then(|text| serde_json::from_str::<Rect>(&text).ok());
    let visible = input(visible_json).and_then(|text| serde_json::from_str::<Rect>(&text).ok());
    let decision = match (unsafe { state.as_mut() }, frame, visible) {
        (Some(state), Some(frame), Some(visible)) => state.inner.observe(frame, visible),
        _ => WindowDecision::Keep,
    };
    output(serde_json::to_string(&decision).unwrap_or_else(|_| "{\"decision\":\"keep\"}".into()))
}

/// Grid layout: returns a `Rect` array in the same order as `frames_json`.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_window_arrange(
    frames_json: *const c_char,
    bounds_json: *const c_char,
    gap: f64,
) -> *mut c_char {
    let frames: Vec<Rect> = input(frames_json)
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();
    let bounds = input(bounds_json).and_then(|text| serde_json::from_str::<Rect>(&text).ok());
    let arranged = match bounds {
        Some(bounds) => arrange(&frames, bounds, gap.max(0.0)),
        None => Vec::new(),
    };
    output(serde_json::to_string(&arranged).unwrap_or_else(|_| "[]".into()))
}

// ---------------------------------------------------------------------------
// Wallpaper
// ---------------------------------------------------------------------------

/// Returns a `WallpaperChoice` JSON object or `null`.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_wallpaper_choose(
    config_json: *const c_char,
    now_minutes: u32,
    epoch_minutes: u64,
    is_dark: bool,
    light_files_json: *const c_char,
    dark_files_json: *const c_char,
    seed: u64,
) -> *mut c_char {
    let config = input(config_json)
        .and_then(|text| serde_json::from_str::<WallpaperConfig>(&text).ok())
        .unwrap_or_default();
    let light_files: Vec<String> = input(light_files_json)
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();
    let dark_files: Vec<String> = input(dark_files_json)
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();

    match choose_wallpaper(
        &config,
        now_minutes,
        epoch_minutes,
        is_dark,
        &light_files,
        &dark_files,
        seed,
    ) {
        Some(choice) => output(serde_json::to_string(&choice).unwrap_or_else(|_| "null".into())),
        None => output("null".to_string()),
    }
}

/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
#[no_mangle]
pub unsafe extern "C" fn di_wallpaper_filter(
    files_json: *const c_char,
    exclude_json: *const c_char,
) -> *mut c_char {
    let files: Vec<String> = input(files_json)
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();
    let exclude: Vec<String> = input(exclude_json)
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();
    output(
        serde_json::to_string(&di_core::wallpaper::filter_files(&files, &exclude))
            .unwrap_or_else(|_| "[]".into()),
    )
}

/// Advance the folder shuffle bag. Returns `{"path":…,"bag":[…]}` or `null`.
/// `last` may be null.
#[no_mangle]
/// # Safety
/// Pointers must be valid for the duration of the call; nullable
/// arguments are documented in the module header and DICore.h.
pub unsafe extern "C" fn di_wallpaper_bag_next(
    files_json: *const c_char,
    bag_json: *const c_char,
    last: *const c_char,
    seed: u64,
) -> *mut c_char {
    let files: Vec<String> = input(files_json)
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();
    let bag: Vec<String> = input(bag_json)
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();
    let last = input(last);

    match di_core::wallpaper::next_in_bag(&files, &bag, last.as_deref(), seed) {
        Some(step) => output(serde_json::to_string(&step).unwrap_or_else(|_| "null".into())),
        None => output("null".to_string()),
    }
}

/// Returns `{"sunrise":…,"sunset":…}` in minutes after midnight, or `null`.
#[no_mangle]
pub extern "C" fn di_solar_times(
    latitude: f64,
    longitude: f64,
    day_of_year: u32,
    utc_offset_minutes: i32,
) -> *mut c_char {
    match di_core::wallpaper::solar_minutes(latitude, longitude, day_of_year, utc_offset_minutes) {
        Some((sunrise, sunset)) => {
            output(serde_json::json!({ "sunrise": sunrise, "sunset": sunset }).to_string())
        }
        None => output("null".to_string()),
    }
}

// ---------------------------------------------------------------------------
// Login item planning
// ---------------------------------------------------------------------------

#[no_mangle]
pub extern "C" fn di_login_plan(desired: bool, status: u32, path_matches: bool) -> u32 {
    plan(desired, LoginStatus::from_code(status), path_matches).code()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn take(pointer: *mut c_char) -> String {
        let text = unsafe { CStr::from_ptr(pointer) }
            .to_str()
            .expect("utf8")
            .to_owned();
        unsafe { di_string_free(pointer) };
        text
    }

    #[test]
    fn config_default_json_decodes() {
        let json = take(di_config_default_json());
        let config: Config = serde_json::from_str(&json).expect("config json");
        assert_eq!(config, Config::default());
    }

    #[test]
    fn emoji_roundtrip_across_ffi() {
        let input = CString::new(":rocket:").unwrap();
        let result = take(unsafe { di_emoji_expand(input.as_ptr(), true, false) });
        assert_eq!(result, "🚀");
    }

    #[test]
    fn focus_state_is_opaque_but_usable() {
        let state = unsafe { di_focus_new(std::ptr::null()) };
        assert!(!state.is_null());
        let hit =
            CString::new(r#"{"pid":1,"window_id":2,"bundle_id":"com.example.App","title":"Doc"}"#)
                .unwrap();
        let action = take(unsafe { di_focus_mouse_move(state, 0.0, 0.0, 10, hit.as_ptr()) });
        assert!(action.contains("\"action\":\"none\"") || action.contains("\"activate\""));
        unsafe { di_focus_free(state) };
    }

    #[test]
    fn login_codes() {
        assert_eq!(di_login_plan(true, 2, true), 3); // requires approval -> settings
        assert_eq!(di_login_plan(true, 0, true), 0); // enabled + correct path -> none
    }
}
