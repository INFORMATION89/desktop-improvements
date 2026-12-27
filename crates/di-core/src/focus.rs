//! Low-latency focus-follows-mouse state machine.
//!
//! This is the AutoRaise behaviour rebuilt around pointer events instead of a
//! fixed polling loop, and it is the part that fixes the slow focus switching:
//!
//! * hit-testing happens in the shell and is only repeated when the pointer
//!   actually moves, so the engine sees one window identity instead of doing
//!   Accessibility queries on every 50 ms tick;
//! * the same window is never activated twice;
//! * the active app's own windows are left alone, so a raise cannot dismiss
//!   its popovers, sheets or menus;
//! * a short cooldown stops two overlapping windows from ping-ponging focus;
//! * the shell asks for [`FocusState::next_deadline_ms`] and sleeps exactly
//!   until the activation is due instead of waking up forever.

use crate::config::FocusConfig;
use crate::matcher::matches;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Point {
    pub x: f64,
    pub y: f64,
}

impl Point {
    pub fn distance(self, other: Point) -> f64 {
        ((self.x - other.x).powi(2) + (self.y - other.y).powi(2)).sqrt()
    }
}

/// Stable identity of a window across the FFI boundary.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct WindowKey {
    pub pid: i32,
    pub window_id: u32,
}

/// Minimal window description produced by the platform shell.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WindowInfo {
    pub pid: i32,
    pub window_id: u32,
    pub bundle_id: String,
    pub title: String,
}

impl WindowInfo {
    pub fn key(&self) -> WindowKey {
        WindowKey {
            pid: self.pid,
            window_id: self.window_id,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ActivateReason {
    /// The pointer entered a different window and no settle delay was required.
    WindowChanged,
    /// The pointer stopped and the settle/delay deadline expired.
    MouseStopped,
    /// A delayed activation fired from a timer tick.
    Delayed,
    /// The pointer clicked the window in click-to-focus mode.
    Clicked,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum FocusAction {
    None,
    Activate {
        window: WindowInfo,
        reason: ActivateReason,
    },
}

impl FocusAction {
    pub fn is_activate(&self) -> bool {
        matches!(self, FocusAction::Activate { .. })
    }
}

pub struct FocusState {
    cfg: FocusConfig,
    last_cursor: Option<Point>,
    last_move_at_ms: u64,
    hover: Option<WindowInfo>,
    hover_since_ms: u64,
    focused: Option<WindowInfo>,
    last_activation: Option<(WindowKey, u64)>,
    suppressed: bool,
    activations: u64,
}

impl FocusState {
    pub fn new(cfg: FocusConfig) -> Self {
        Self {
            cfg,
            last_cursor: None,
            last_move_at_ms: 0,
            hover: None,
            hover_since_ms: 0,
            focused: None,
            last_activation: None,
            suppressed: false,
            activations: 0,
        }
    }

    pub fn config(&self) -> &FocusConfig {
        &self.cfg
    }

    pub fn set_config(&mut self, cfg: FocusConfig) {
        self.cfg = cfg;
    }

    /// Pressing the configured disable key pauses the engine.
    pub fn set_suppressed(&mut self, suppressed: bool) {
        self.suppressed = suppressed;
    }

    /// The shell reports the window that actually has focus.
    pub fn on_focus_changed(&mut self, window: Option<WindowInfo>) {
        self.focused = window;
    }

    /// Feed a pointer-move event. `hit` is the window under the pointer, if any.
    pub fn on_mouse_move(
        &mut self,
        cursor: Point,
        now_ms: u64,
        hit: Option<&WindowInfo>,
    ) -> FocusAction {
        let moved = match self.last_cursor {
            Some(previous) => previous.distance(cursor),
            None => f64::MAX,
        };
        self.last_cursor = Some(cursor);
        if moved >= self.cfg.mouse_delta.max(0.0) {
            self.last_move_at_ms = now_ms;
        }
        self.consider(now_ms, hit, false)
    }

    /// Feed a timer tick. The shell schedules it with [`Self::next_deadline_ms`].
    pub fn on_tick(&mut self, now_ms: u64, hit: Option<&WindowInfo>) -> FocusAction {
        self.consider(now_ms, hit, true)
    }

    /// Feed a pointer click. In click-to-focus mode this is the only event that
    /// can activate a window; in hover mode the system already focuses on click.
    pub fn on_mouse_down(&mut self, now_ms: u64, hit: Option<&WindowInfo>) -> FocusAction {
        if !self.cfg.enabled || self.suppressed || !self.cfg.click_to_focus {
            return FocusAction::None;
        }
        let Some(hit) = hit else {
            return FocusAction::None;
        };
        if self.blocked(hit, now_ms) {
            return FocusAction::None;
        }

        self.hover = Some(hit.clone());
        self.record_activation(hit, now_ms);
        FocusAction::Activate {
            window: hit.clone(),
            reason: ActivateReason::Clicked,
        }
    }

    /// Absolute timestamp (same clock as `now_ms`) at which the next decision
    /// could change, or `None` when there is nothing pending.
    pub fn next_deadline_ms(&self, now_ms: u64) -> Option<u64> {
        if !self.cfg.enabled || self.suppressed {
            return None;
        }
        if self.cfg.click_to_focus {
            return None;
        }
        let hover = self.hover.as_ref()?;
        // These blocks only clear when focus moves or the configuration
        // changes. Scheduling a tick for them would fire a zero-delay timer
        // forever, because the hover deadline is already in the past.
        if self.blocked_until_focus_changes(hover) {
            return None;
        }
        let mut at = self.hover_since_ms.saturating_add(self.cfg.delay_ms);
        if self.cfg.require_mouse_stop {
            at = at.max(self.last_move_at_ms.saturating_add(self.cfg.settle_ms));
        }
        if let Some((key, activated_at)) = self.last_activation {
            if key == hover.key() {
                at = at.max(activated_at.saturating_add(self.cfg.cooldown_ms));
            }
        }
        Some(at.max(now_ms))
    }

    pub fn activations(&self) -> u64 {
        self.activations
    }

    pub fn should_ignore(&self, window: &WindowInfo) -> bool {
        self.cfg
            .ignore_apps
            .iter()
            .any(|pattern| matches(pattern, &window.bundle_id) || matches(pattern, &window.title))
            || self
                .cfg
                .ignore_titles
                .iter()
                .any(|pattern| matches(pattern, &window.title))
    }

    /// Checks shared by hover and click activation.
    fn blocked(&self, window: &WindowInfo, now_ms: u64) -> bool {
        if self.blocked_until_focus_changes(window) {
            return true;
        }
        if let Some((key, activated_at)) = self.last_activation {
            if key == window.key() && now_ms.saturating_sub(activated_at) < self.cfg.cooldown_ms {
                return true;
            }
        }
        false
    }

    /// Reasons a window cannot be activated until focus or settings change,
    /// as opposed to the cooldown, which clears on its own after a deadline.
    fn blocked_until_focus_changes(&self, window: &WindowInfo) -> bool {
        if self.should_ignore(window) {
            return true;
        }
        if let Some(focused) = &self.focused {
            if self
                .cfg
                .stay_focused_bundle_ids
                .iter()
                .any(|bundle| matches(bundle, &focused.bundle_id))
            {
                return true;
            }
        }
        if self.focused.as_ref().map(WindowInfo::key) == Some(window.key()) {
            return true;
        }
        // The app is already active. Raising another of its windows dismisses
        // its popovers, sheets and menus (a browser extension panel, for
        // example), so leave the app alone; its own windows are switched by
        // clicking.
        if self.focused.as_ref().map(|focused| focused.pid) == Some(window.pid) {
            return true;
        }
        false
    }

    fn record_activation(&mut self, window: &WindowInfo, now_ms: u64) {
        self.last_activation = Some((window.key(), now_ms));
        self.focused = Some(window.clone());
        self.activations += 1;
    }

    fn consider(&mut self, now_ms: u64, hit: Option<&WindowInfo>, tick: bool) -> FocusAction {
        if !self.cfg.enabled || self.suppressed {
            return FocusAction::None;
        }

        let Some(hit) = hit else {
            self.hover = None;
            return FocusAction::None;
        };

        let window_changed = self.hover.as_ref().map(WindowInfo::key) != Some(hit.key());
        if window_changed {
            self.hover = Some(hit.clone());
            self.hover_since_ms = now_ms;
        }

        if self.cfg.click_to_focus {
            return FocusAction::None;
        }

        let Some(hover) = self.hover.clone() else {
            return FocusAction::None;
        };

        if self.cfg.require_mouse_stop
            && now_ms.saturating_sub(self.last_move_at_ms) < self.cfg.settle_ms
        {
            return FocusAction::None;
        }
        if now_ms.saturating_sub(self.hover_since_ms) < self.cfg.delay_ms {
            return FocusAction::None;
        }
        if self.blocked(&hover, now_ms) {
            return FocusAction::None;
        }
        self.record_activation(&hover, now_ms);

        let reason = if window_changed {
            ActivateReason::WindowChanged
        } else if tick {
            ActivateReason::MouseStopped
        } else {
            ActivateReason::Delayed
        };
        FocusAction::Activate {
            window: hover,
            reason,
        }
    }
}

#[cfg(test)]
mod tests {
    // Test setup mutates one field at a time on purpose.
    #![allow(clippy::field_reassign_with_default)]

    use super::*;

    fn window(bundle: &str, id: u32, title: &str) -> WindowInfo {
        window_of(42, bundle, id, title)
    }

    fn window_of(pid: i32, bundle: &str, id: u32, title: &str) -> WindowInfo {
        WindowInfo {
            pid,
            window_id: id,
            bundle_id: bundle.to_string(),
            title: title.to_string(),
        }
    }

    fn activated(action: &FocusAction) -> Option<&WindowInfo> {
        match action {
            FocusAction::Activate { window, .. } => Some(window),
            FocusAction::None => None,
        }
    }

    #[test]
    fn focuses_one_frame_after_pointer_stops() {
        let mut cfg = FocusConfig::default();
        cfg.settle_ms = 16;
        let mut state = FocusState::new(cfg);
        let editor = window("com.example.Editor", 7, "Editor");
        let mut now = 1_000;

        assert_eq!(
            state.on_mouse_move(Point { x: 10.0, y: 10.0 }, now, Some(&editor)),
            FocusAction::None
        );
        for _ in 0..5 {
            now += 8;
            assert_eq!(
                state.on_mouse_move(Point { x: 11.0, y: 11.0 }, now, Some(&editor)),
                FocusAction::None
            );
        }

        let deadline = state.next_deadline_ms(now).expect("a deadline");
        assert!(
            deadline <= now + 16,
            "deadline {deadline} should be within one frame of {now}"
        );

        now = deadline;
        let action = state.on_tick(now, Some(&editor));
        assert_eq!(activated(&action).map(|w| w.window_id), Some(7));
    }

    #[test]
    fn never_reactivates_the_same_window() {
        let mut cfg = FocusConfig::default();
        cfg.require_mouse_stop = false;
        let mut state = FocusState::new(cfg);
        let editor = window("com.example.Editor", 7, "Editor");

        assert!(state
            .on_mouse_move(Point { x: 0.0, y: 0.0 }, 10, Some(&editor))
            .is_activate());
        assert_eq!(
            state.on_mouse_move(Point { x: 1.0, y: 1.0 }, 20, Some(&editor)),
            FocusAction::None
        );
        assert_eq!(state.on_tick(50, Some(&editor)), FocusAction::None);
        assert_eq!(state.activations(), 1);
    }

    #[test]
    fn ignores_configured_apps_and_titles() {
        let mut cfg = FocusConfig::default();
        cfg.require_mouse_stop = false;
        cfg.ignore_apps = vec!["intellij".into()];
        cfg.ignore_titles = vec!["window".into()];
        let mut state = FocusState::new(cfg);

        let ide = window("com.jetbrains.intellij", 1, "Project");
        assert_eq!(
            state.on_mouse_move(Point { x: 0.0, y: 0.0 }, 10, Some(&ide)),
            FocusAction::None
        );

        let popup = window("com.example.App", 2, "window");
        assert_eq!(
            state.on_mouse_move(Point { x: 0.0, y: 0.0 }, 20, Some(&popup)),
            FocusAction::None
        );

        let normal = window("com.example.App", 3, "Document");
        assert!(state
            .on_mouse_move(Point { x: 0.0, y: 0.0 }, 30, Some(&normal))
            .is_activate());
    }

    #[test]
    fn respects_stay_focused_apps() {
        let mut cfg = FocusConfig::default();
        cfg.require_mouse_stop = false;
        cfg.stay_focused_bundle_ids = vec!["com.apple.Terminal".into()];
        let mut state = FocusState::new(cfg);
        let terminal = window("com.apple.Terminal", 1, "zsh");
        let other = window("com.example.Editor", 2, "Editor");
        state.on_focus_changed(Some(terminal));

        assert_eq!(
            state.on_mouse_move(Point { x: 0.0, y: 0.0 }, 10, Some(&other)),
            FocusAction::None
        );
        assert_eq!(state.next_deadline_ms(10), None);
    }

    #[test]
    fn cooldown_prevents_ping_pong() {
        let mut cfg = FocusConfig::default();
        cfg.require_mouse_stop = false;
        cfg.cooldown_ms = 100;
        let mut state = FocusState::new(cfg);
        let a = window_of(1, "a", 1, "A");
        let b = window_of(2, "b", 2, "B");

        assert!(state
            .on_mouse_move(Point { x: 0.0, y: 0.0 }, 0, Some(&a))
            .is_activate());
        state.on_focus_changed(Some(b));
        assert_eq!(
            state.on_mouse_move(Point { x: 1.0, y: 1.0 }, 50, Some(&a)),
            FocusAction::None
        );
        assert_eq!(state.next_deadline_ms(50), Some(100));
        assert!(state
            .on_mouse_move(Point { x: 2.0, y: 2.0 }, 120, Some(&a))
            .is_activate());
    }

    #[test]
    fn leaves_the_active_apps_own_windows_alone() {
        let mut cfg = FocusConfig::default();
        cfg.require_mouse_stop = false;
        let mut state = FocusState::new(cfg);
        let main = window_of(42, "com.example.Browser", 1, "Page");
        let popup = window_of(42, "com.example.Browser", 2, "Popup");
        state.on_focus_changed(Some(main.clone()));

        // Hovering a popover of the frontmost app must not raise anything.
        assert_eq!(
            state.on_mouse_move(Point { x: 0.0, y: 0.0 }, 10, Some(&popup)),
            FocusAction::None
        );
        // Nor may the main window be re-raised over it. Neither block can
        // clear without a focus change, so no timer may be scheduled.
        assert_eq!(state.next_deadline_ms(10), None);
        assert_eq!(
            state.on_mouse_move(Point { x: 1.0, y: 1.0 }, 20, Some(&main)),
            FocusAction::None
        );
        assert_eq!(state.next_deadline_ms(20), None);
        assert_eq!(state.activations(), 0);
    }

    #[test]
    fn mouse_delta_filters_jitter() {
        let mut cfg = FocusConfig::default();
        cfg.mouse_delta = 10.0;
        cfg.settle_ms = 16;
        let mut state = FocusState::new(cfg);
        let w = window("w", 1, "W");

        state.on_mouse_move(Point { x: 0.0, y: 0.0 }, 0, Some(&w));
        // 2 px of jitter must not reset the "pointer stopped" clock.
        assert_eq!(
            state.on_mouse_move(Point { x: 2.0, y: 0.0 }, 10, Some(&w)),
            FocusAction::None
        );
        assert!(state.on_tick(16, Some(&w)).is_activate());
    }

    #[test]
    fn disabled_engine_does_nothing() {
        let mut cfg = FocusConfig::default();
        cfg.enabled = false;
        let mut state = FocusState::new(cfg);
        let w = window("w", 1, "W");
        assert_eq!(
            state.on_mouse_move(Point { x: 0.0, y: 0.0 }, 10, Some(&w)),
            FocusAction::None
        );
        assert_eq!(state.next_deadline_ms(10), None);
    }

    #[test]
    fn no_deadline_once_the_window_is_focused() {
        let mut cfg = FocusConfig::default();
        cfg.require_mouse_stop = false;
        let mut state = FocusState::new(cfg);
        let w = window("w", 1, "W");
        assert!(state
            .on_mouse_move(Point { x: 0.0, y: 0.0 }, 10, Some(&w))
            .is_activate());
        assert_eq!(state.next_deadline_ms(10), None);
    }

    #[test]
    fn click_mode_does_not_focus_on_hover() {
        let mut cfg = FocusConfig::default();
        cfg.click_to_focus = true;
        cfg.require_mouse_stop = false;
        let mut state = FocusState::new(cfg);
        let w = window("w", 1, "W");

        assert_eq!(
            state.on_mouse_move(Point { x: 0.0, y: 0.0 }, 10, Some(&w)),
            FocusAction::None
        );
        assert_eq!(state.next_deadline_ms(10), None);
        assert!(state.on_mouse_down(20, Some(&w)).is_activate());
        assert_eq!(state.on_mouse_down(30, Some(&w)), FocusAction::None);
    }

    #[test]
    fn click_mode_still_honors_ignore_lists() {
        let mut cfg = FocusConfig::default();
        cfg.click_to_focus = true;
        cfg.ignore_apps = vec!["slack".into()];
        let mut state = FocusState::new(cfg);
        let slack = window("com.tinyspeck.slackmacgap", 1, "Slack");
        assert_eq!(state.on_mouse_down(10, Some(&slack)), FocusAction::None);
    }

    #[test]
    fn hover_mode_leaves_clicks_to_the_system() {
        let mut cfg = FocusConfig::default();
        cfg.require_mouse_stop = false;
        let mut state = FocusState::new(cfg);
        let w = window("w", 1, "W");
        assert!(state
            .on_mouse_move(Point { x: 0.0, y: 0.0 }, 10, Some(&w))
            .is_activate());
        assert_eq!(state.on_mouse_down(20, Some(&w)), FocusAction::None);
    }
}
