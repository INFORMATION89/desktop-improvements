import CoreGraphics
import Foundation

/// Named values shared by the macOS shell.
///
/// Anything used more than once, or that is a tunable behaviour, lives here
/// instead of being a literal at the call site. Spacing follows a small 4 pt
/// scale (4 / 8 / 12 / 16) rather than one-off values.
enum Metrics {
    // Window and content
    static let windowDefaultWidth: CGFloat = 720
    static let windowDefaultHeight: CGFloat = 520
    static let windowMinWidth: CGFloat = 680
    static let windowMinHeight: CGFloat = 480
    static let contentMinWidth: CGFloat = 560
    static let contentMinHeight: CGFloat = 420

    // Spacing (4 pt-derived, used by the settings UI)
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8

    // Controls
    static let appIconSize: CGFloat = 16

    // Focus engine
    static let axMessagingTimeout: Float = 0.25
    static let focusRetryDelayMs: UInt64 = 300
    static let spaceChangeSettleMs: Int = 250
    static let warpCenter: Double = 0.5

    // Window keeper
    static let keeperPollMs: Int = 250
    static let keeperPollLeewayMs: Int = 50
    static let keeperApplyGuardMs: UInt64 = 400
    static let keeperPostDropGraceMs: UInt64 = 500
    static let keeperPostDropTickMs: Int = 520
    static let animationDuration: Double = 0.3
    static let animationMinimumFrameDelta: CGFloat = 1
    static let animationMinimumIntervalMs: Int = 8
    static let animationLeewayMs: Int = 1
    static let minimumRefreshRate: Int = 60

    // Wallpaper
    static let wallpaperPollSeconds: Int = 30
    static let wallpaperPollLeewaySeconds: Int = 5
    static let wallpaperWriteDebounceMs: Int = 150
    static let wallpaperPreviewHeight: CGFloat = 150
    static let wallpaperPreviewCorner: CGFloat = 10
    static let carouselThumbWidth: CGFloat = 120
    static let carouselThumbHeight: CGFloat = 68
    static let carouselCorner: CGFloat = 6
    static let wallpaperPreviewPixelSize: Int = 1_600
    static let carouselPixelSize: Int = 360
}
