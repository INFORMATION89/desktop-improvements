//! Window geometry decisions for the macOS Window Keeper.
//!
//! The goal is *subtle* correction, not tiling. If a window was maximized and
//! drifts by a few points, it snaps back. A real resize is respected. Windows
//! that end up under the Dock or past a screen edge are pulled back in.

use crate::config::WindowConfig;
use serde::{Deserialize, Serialize};

/// Fraction of the visible frame that counts as "maximized".
const MAXIMIZE_FRACTION: f64 = 0.95;
/// Frames closer than this are considered identical.
const FRAME_EPSILON: f64 = 0.5;

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Rect {
    pub fn new(x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            x,
            y,
            width,
            height,
        }
    }

    pub fn max_x(self) -> f64 {
        self.x + self.width
    }

    pub fn max_y(self) -> f64 {
        self.y + self.height
    }

    pub fn is_valid(self) -> bool {
        self.width > 1.0 && self.height > 1.0
    }

    /// Largest edge-to-edge difference between two rectangles.
    pub fn deviation(self, other: Rect) -> f64 {
        (self.x - other.x)
            .abs()
            .max((self.y - other.y).abs())
            .max((self.width - other.width).abs())
            .max((self.height - other.height).abs())
    }

    /// Shrink each edge inwards, never below a 1 pt size.
    pub fn inset(self, amount: f64) -> Rect {
        let amount = amount.max(0.0);
        Rect {
            x: self.x + amount,
            y: self.y + amount,
            width: (self.width - amount * 2.0).max(1.0),
            height: (self.height - amount * 2.0).max(1.0),
        }
    }

    /// Move (and only if necessary, shrink) this rectangle into `bounds`.
    pub fn clamped(self, bounds: Rect) -> Rect {
        if !bounds.is_valid() {
            return self;
        }
        let width = self.width.min(bounds.width);
        let height = self.height.min(bounds.height);
        let max_x = (bounds.max_x() - width).max(bounds.x);
        let max_y = (bounds.max_y() - height).max(bounds.y);
        Rect {
            x: self.x.clamp(bounds.x, max_x),
            y: self.y.clamp(bounds.y, max_y),
            width,
            height,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "decision", rename_all = "snake_case")]
pub enum WindowDecision {
    Keep,
    Snap { frame: Rect },
    Clamp { frame: Rect },
}

/// Per-window state. The shell keeps one of these per window id.
pub struct WindowKeeper {
    config: WindowConfig,
    maximized: bool,
    last_frame: Option<Rect>,
}

impl WindowKeeper {
    pub fn new(config: WindowConfig) -> Self {
        Self {
            config,
            maximized: false,
            last_frame: None,
        }
    }

    pub fn set_config(&mut self, config: WindowConfig) {
        self.config = config;
    }

    pub fn is_maximized(&self) -> bool {
        self.maximized
    }

    /// Observe the window's current frame and the visible frame of its screen.
    pub fn observe(&mut self, frame: Rect, visible: Rect) -> WindowDecision {
        if !frame.is_valid() || !visible.is_valid() {
            return WindowDecision::Keep;
        }

        let previous = self.last_frame.replace(frame);
        let target = visible.inset(self.config.edge_margin);

        if self.config.preserve_maximized {
            let deviation = frame.deviation(target);

            if self.maximized {
                if deviation <= FRAME_EPSILON {
                    return WindowDecision::Keep;
                }
                let changed = previous
                    .map(|last| frame.deviation(last))
                    .unwrap_or(f64::MAX);
                // Only correct a frame that has actually settled. While Loop
                // (or another tool) animates a window, frames keep changing and
                // we must not pull them back.
                let stable = changed <= 1.0;
                if deviation <= self.config.drift_tolerance && stable {
                    return WindowDecision::Snap { frame: target };
                }
                if deviation <= self.config.intentional_threshold
                    && changed <= self.config.intentional_threshold
                {
                    return if stable {
                        WindowDecision::Snap { frame: target }
                    } else {
                        WindowDecision::Keep
                    };
                }
                // A real move or resize: the user (or another tool) meant it.
                self.maximized = false;
            } else if self.looks_maximized(frame, target) {
                // Only trust this once the frame has settled: an animating
                // window can still look maximized on its first frames.
                let stable = previous
                    .map(|last| frame.deviation(last) <= 1.0)
                    .unwrap_or(true);
                if !stable {
                    return WindowDecision::Keep;
                }
                self.maximized = true;
                return if deviation > FRAME_EPSILON {
                    WindowDecision::Snap { frame: target }
                } else {
                    WindowDecision::Keep
                };
            }
        }

        if !self.config.keep_on_screen {
            return WindowDecision::Keep;
        }

        let clamped = frame.clamped(target);
        if clamped.deviation(frame) > FRAME_EPSILON {
            WindowDecision::Clamp { frame: clamped }
        } else {
            WindowDecision::Keep
        }
    }

    fn looks_maximized(&self, frame: Rect, visible: Rect) -> bool {
        frame.width >= visible.width * MAXIMIZE_FRACTION
            && frame.height >= visible.height * MAXIMIZE_FRACTION
            && (frame.x - visible.x).abs() <= self.config.intentional_threshold
            && (frame.y - visible.y).abs() <= self.config.intentional_threshold
    }
}

/// One-shot grid layout of several windows inside `bounds`.
///
/// Frames are sorted top-to-bottom, left-to-right before being placed, and the
/// result is returned in the input order. The last row is stretched across the
/// remaining columns so no empty cell is left behind.
pub fn arrange(frames: &[Rect], bounds: Rect, gap: f64) -> Vec<Rect> {
    let count = frames.len();
    if count == 0 || !bounds.is_valid() {
        return Vec::new();
    }
    let gap = gap.max(0.0);
    let columns = (count as f64).sqrt().ceil() as usize;
    let rows = count.div_ceil(columns);

    let mut order: Vec<usize> = (0..count).collect();
    order.sort_by(|&a, &b| {
        frames[a]
            .y
            .total_cmp(&frames[b].y)
            .then(frames[a].x.total_cmp(&frames[b].x))
    });

    let mut out = vec![bounds; count];
    let available_height = (bounds.height - gap * rows.saturating_sub(1) as f64).max(0.0);
    let cell_height = available_height / rows as f64;

    for row in 0..rows {
        let start = row * columns;
        let in_row = (count - start).min(columns);
        if in_row == 0 {
            break;
        }
        let available_width = (bounds.width - gap * in_row.saturating_sub(1) as f64).max(0.0);
        let cell_width = available_width / in_row as f64;
        for column in 0..in_row {
            let index = order[start + column];
            out[index] = Rect {
                x: bounds.x + column as f64 * (cell_width + gap),
                y: bounds.y + row as f64 * (cell_height + gap),
                width: cell_width,
                height: cell_height,
            };
        }
    }
    out
}

#[cfg(test)]
mod tests {
    // Test setup mutates one field at a time on purpose.
    #![allow(clippy::field_reassign_with_default)]

    use super::*;

    fn visible() -> Rect {
        Rect::new(0.0, 25.0, 1440.0, 830.0)
    }

    fn config() -> WindowConfig {
        let mut config = WindowConfig::default();
        config.edge_margin = 0.0;
        config
    }

    #[test]
    fn margin_is_respected_when_maximizing() {
        let mut cfg = config();
        cfg.edge_margin = 8.0;
        let mut keeper = WindowKeeper::new(cfg);
        let target = Rect::new(8.0, 33.0, 1424.0, 814.0);
        // A full-size window is recognized as maximized and inset to leave the
        // system gap.
        assert_eq!(
            keeper.observe(visible(), visible()),
            WindowDecision::Snap { frame: target }
        );
        assert_eq!(keeper.observe(target, visible()), WindowDecision::Keep);
    }

    #[test]
    fn maximized_window_stays_maximized_after_small_drift() {
        let mut keeper = WindowKeeper::new(config());
        let target = visible();
        assert_eq!(keeper.observe(target, target), WindowDecision::Keep);
        assert!(keeper.is_maximized());

        let drifted = Rect::new(0.0, 25.0, 1440.0, 824.0);
        // First sighting could still be a moving window: wait one tick.
        assert_eq!(keeper.observe(drifted, target), WindowDecision::Keep);
        // Stable drift: snap back.
        assert_eq!(
            keeper.observe(drifted, target),
            WindowDecision::Snap { frame: target }
        );

        // The shell applied the snap.
        assert_eq!(keeper.observe(target, target), WindowDecision::Keep);

        let nudged = Rect::new(3.0, 27.0, 1438.0, 828.0);
        assert_eq!(keeper.observe(nudged, target), WindowDecision::Keep);
        assert_eq!(
            keeper.observe(nudged, target),
            WindowDecision::Snap { frame: target }
        );
    }

    #[test]
    fn intentional_resize_is_respected() {
        let mut keeper = WindowKeeper::new(config());
        let target = visible();
        keeper.observe(target, target);

        let resized = Rect::new(100.0, 100.0, 900.0, 600.0);
        assert_eq!(keeper.observe(resized, target), WindowDecision::Keep);
        assert!(!keeper.is_maximized());
    }

    #[test]
    fn window_is_pulled_back_inside_the_screen() {
        let mut keeper = WindowKeeper::new(config());
        let frame = Rect::new(1300.0, 700.0, 500.0, 400.0);
        let expected = Rect::new(940.0, 455.0, 500.0, 400.0);
        assert_eq!(
            keeper.observe(frame, visible()),
            WindowDecision::Clamp { frame: expected }
        );
    }

    #[test]
    fn oversized_window_is_shrunk_to_the_visible_frame() {
        let mut keeper = WindowKeeper::new(config());
        let frame = Rect::new(-40.0, -30.0, 1600.0, 900.0);
        assert_eq!(
            keeper.observe(frame, visible()),
            WindowDecision::Clamp { frame: visible() }
        );
    }

    #[test]
    fn inside_window_is_kept() {
        let mut keeper = WindowKeeper::new(config());
        let frame = Rect::new(100.0, 100.0, 800.0, 600.0);
        assert_eq!(keeper.observe(frame, visible()), WindowDecision::Keep);
    }

    #[test]
    fn offscreen_clamp_can_be_disabled() {
        let mut cfg = config();
        cfg.keep_on_screen = false;
        cfg.preserve_maximized = false;
        let mut keeper = WindowKeeper::new(cfg);
        let frame = Rect::new(5000.0, 5000.0, 500.0, 400.0);
        assert_eq!(keeper.observe(frame, visible()), WindowDecision::Keep);
    }

    #[test]
    fn does_not_fight_an_animation() {
        let mut keeper = WindowKeeper::new(config());
        let target = visible();
        keeper.observe(target, target);
        assert!(keeper.is_maximized());

        // Loop starts shrinking the window: the first frame is only slightly
        // different, but it is still moving, so we wait instead of snapping.
        let first = Rect::new(0.0, 25.0, 1430.0, 820.0);
        assert_eq!(keeper.observe(first, target), WindowDecision::Keep);

        // The next frame shows the real intent: a half-screen snap.
        let half = Rect::new(0.0, 25.0, 720.0, 830.0);
        assert_eq!(keeper.observe(half, target), WindowDecision::Keep);
        assert!(!keeper.is_maximized());
    }

    #[test]
    fn does_not_repromote_mid_animation() {
        let mut keeper = WindowKeeper::new(config());
        let target = visible();
        keeper.observe(target, target);
        assert!(keeper.is_maximized());

        // An intentional move demotes the maximized state.
        let moved = Rect::new(300.0, 25.0, 1440.0, 830.0);
        keeper.observe(moved, target);
        assert!(!keeper.is_maximized());

        // A later animation frame still looks maximized but is moving; it must
        // not be promoted and pulled back.
        let nearly = Rect::new(8.0, 25.0, 1435.0, 828.0);
        assert_eq!(keeper.observe(nearly, target), WindowDecision::Keep);
        assert!(!keeper.is_maximized());
    }

    #[test]
    fn arrange_makes_a_grid() {
        let frames = vec![
            Rect::new(0.0, 0.0, 100.0, 100.0),
            Rect::new(500.0, 0.0, 100.0, 100.0),
            Rect::new(0.0, 500.0, 100.0, 100.0),
            Rect::new(500.0, 500.0, 100.0, 100.0),
        ];
        let bounds = Rect::new(0.0, 0.0, 1000.0, 1000.0);
        let out = arrange(&frames, bounds, 10.0);
        assert_eq!(out.len(), 4);
        assert_eq!(out[0], Rect::new(0.0, 0.0, 495.0, 495.0));
        assert_eq!(out[1], Rect::new(505.0, 0.0, 495.0, 495.0));
        assert_eq!(out[2], Rect::new(0.0, 505.0, 495.0, 495.0));
        assert_eq!(out[3], Rect::new(505.0, 505.0, 495.0, 495.0));
    }

    #[test]
    fn arrange_stretches_the_last_row() {
        let frames = vec![
            Rect::new(0.0, 0.0, 10.0, 10.0),
            Rect::new(20.0, 0.0, 10.0, 10.0),
            Rect::new(0.0, 20.0, 10.0, 10.0),
        ];
        let out = arrange(&frames, Rect::new(0.0, 0.0, 1000.0, 1000.0), 0.0);
        assert_eq!(out[2], Rect::new(0.0, 500.0, 1000.0, 500.0));
    }

    #[test]
    fn arrange_of_nothing_is_empty() {
        assert!(arrange(&[], visible(), 8.0).is_empty());
    }
}
