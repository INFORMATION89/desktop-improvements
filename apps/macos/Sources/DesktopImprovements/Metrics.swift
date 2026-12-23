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

    // Spacing (4 pt scale)
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacingM: CGFloat = 12
    static let spacingL: CGFloat = 16

    // Controls
    static let appIconSize: CGFloat = 16
    static let windowMatchTolerance: CGFloat = 12
    static let pickerWidth: CGFloat = 300
    static let pickerIconSize: CGFloat = 20
    static let rowCorner: CGFloat = 8
    static let pickerBadgeCorner: CGFloat = 4
    static let pickerCorner: CGFloat = 12
    static let badgeTintOpacity: Double = 0.15
    static let pickerCommitDelayMs: Int = 180
    static let pickerResignArmMs: Int = 300
    static let pickerSelectionSeconds: Double = 0.12
    static let pickerFadeInSeconds: Double = 0.18
    static let pickerFadeOutSeconds: Double = 0.15
    static let rowReorderSeconds: Double = 0.18
    static let dropTargetFillOpacity: Double = 0.16
    static let dropTargetStrokeOpacity: Double = 0.9
    static let dropTargetStrokeWidth: CGFloat = 1
    static let dropTargetFadeSeconds: Double = 0.12
    /// Grouped `Form` rows pad their content 10 pt above and below. Browser
    /// rows grow into that padding so the drop area and highlight cover the
    /// full row.
    static let formRowVerticalPadding: CGFloat = 10

    // Focus engine
    static let axMessagingTimeout: Float = 0.25
    static let focusRetryDelayMs: UInt64 = 300
    static let spaceChangeSettleMs: Int = 250
    static let warpCenter: Double = 0.5

    // Window keeper
    static let keeperPollMs: Int = 150
    static let keeperPollLeewayMs: Int = 25
    static let keeperIdleThresholdMs: Int = 1_500
    static let hitTestMinimumDelta: CGFloat = 2
    static let keeperApplyGuardMs: UInt64 = 400
    static let keeperPostDropGraceMs: UInt64 = 350
    static let keeperPostDropTickMs: Int = 380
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
    static let quickLookPixelSize: Int = 3_000
    static let quickLookWidth: CGFloat = 720
    static let quickLookHeight: CGFloat = 520
}
