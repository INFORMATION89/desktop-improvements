import AppKit
import SwiftUI

/// Compact "open this link in…" dialog, styled like Browserino's prompt:
/// a blurred popover with accent-selected rows and number shortcuts.
struct BrowserPickerView: View {
    let url: URL
    let browsers: [InstalledBrowser]
    let onPick: (InstalledBrowser, Bool) -> Void
    let onCancel: () -> Void

    @State private var highlighted = 0
    @State private var remember = false
    @State private var committing: InstalledBrowser?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: Metrics.spacingXS) {
                ForEach(
                    Array(browsers.prefix(9).enumerated()),
                    id: \.element.id
                ) { index, browser in
                    row(index: index, browser: browser)
                }
            }
            .padding(Metrics.spacingM)

            Divider()

            HStack(spacing: Metrics.spacingXS) {
                Image(systemName: "link")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(url.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if url.host != nil {
                    Toggle("Remember", isOn: $remember)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                        .help("Always open this site in the chosen browser")
                }
            }
            .padding(.horizontal, Metrics.spacingM)
            .padding(.vertical, Metrics.spacingS)
        }
        .frame(width: Metrics.pickerWidth)
        .background(VisualEffect(material: .popover))
        .clipShape(
            RoundedRectangle(
                cornerRadius: Metrics.pickerCorner,
                style: .continuous
            )
        )
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
        }
        .onMoveCommand { direction in
            guard committing == nil else { return }
            switch direction {
            case .up:
                highlighted = max(0, highlighted - 1)
            case .down:
                highlighted = min(min(9, browsers.count) - 1, highlighted + 1)
            default:
                break
            }
        }
        .onKeyPress { press in
            guard committing == nil else { return .handled }
            if let digit = Int(press.characters),
               digit >= 1,
               digit <= min(9, browsers.count) {
                commit(browsers[digit - 1])
                return .handled
            }
            switch press.key {
            case .return:
                if browsers.indices.contains(highlighted) {
                    commit(browsers[highlighted])
                }
                return .handled
            case .escape:
                onCancel()
                return .handled
            default:
                return .ignored
            }
        }
    }

    /// Pin the highlight on the chosen row for a moment so the selection
    /// reads as a real choice, then let the panel close.
    private func commit(_ browser: InstalledBrowser) {
        guard committing == nil else { return }
        committing = browser
        highlighted = browsers.firstIndex(of: browser) ?? highlighted
        let remembersSite = remember
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(Metrics.pickerCommitDelayMs)
        ) {
            onPick(browser, remembersSite)
        }
    }

    private func row(index: Int, browser: InstalledBrowser) -> some View {
        let selected = index == highlighted
        return Button {
            commit(browser)
        } label: {
            HStack(spacing: Metrics.spacingS) {
                if let icon = icon(for: browser) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(
                            width: Metrics.pickerIconSize,
                            height: Metrics.pickerIconSize
                        )
                }
                Text(browser.name)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(index + 1)")
                    .font(.caption)
                    .padding(.horizontal, Metrics.spacingXS)
                    .padding(.vertical, Metrics.spacingXS)
                    .background(
                        Color.secondary.opacity(0.2),
                        in: RoundedRectangle(
                            cornerRadius: Metrics.pickerBadgeCorner,
                            style: .continuous
                        )
                    )
            }
            .padding(.horizontal, Metrics.spacingS)
            .padding(.vertical, Metrics.spacingXS)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(
                    cornerRadius: Metrics.pickerRowCorner,
                    style: .continuous
                )
                .fill(selected ? Color.accentColor : Color.clear)
            )
            .contentShape(
                RoundedRectangle(
                    cornerRadius: Metrics.pickerRowCorner,
                    style: .continuous
                )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            guard committing == nil, hovering else { return }
            highlighted = index
        }
    }

    private func icon(for browser: InstalledBrowser) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: browser.bundleID
        ) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

private struct VisualEffect: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

@MainActor
final class BrowserPickerWindowController: NSObject, NSWindowDelegate {
    static let shared = BrowserPickerWindowController()

    private var window: NSPanel?
    private var monitorResign = false

    private override init() {
        super.init()
    }

    func show(
        url: URL,
        browsers: [InstalledBrowser],
        onPick: @escaping (InstalledBrowser, Bool) -> Void
    ) {
        close(animated: false, restoreSettings: false)
        guard !browsers.isEmpty else { return }

        let view = BrowserPickerView(
            url: url,
            browsers: browsers,
            onPick: { [weak self] browser, remember in
                onPick(browser, remember)
                self?.close(restoreSettings: false)
            },
            onCancel: { [weak self] in
                self?.close(restoreSettings: true)
            }
        )
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.preferredContentSize]

        let panel = NSPanel(contentViewController: hosting)
        panel.styleMask = [.titled]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true

        panel.layoutIfNeeded()
        position(panel)
        panel.alphaValue = 0

        window = panel
        SettingsWindowController.shared.suspendForPicker()
        // Hide Settings first, then activate: otherwise macOS brings it
        // forward for a moment before the picker appears.
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        // Ignore the resign that happens while the panel is being ordered in.
        monitorResign = false
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(Metrics.pickerResignArmMs)
        ) { [weak self] in
            self?.monitorResign = true
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Metrics.pickerFadeInSeconds
            panel.animator().alphaValue = 1
        }
    }

    func close(animated: Bool = true, restoreSettings: Bool = true) {
        monitorResign = false
        guard let panel = window else {
            if restoreSettings {
                SettingsWindowController.shared.resumeAfterPicker()
            }
            return
        }
        window = nil
        Diagnostics.log("picker.close restore=\(restoreSettings)")

        let finish = {
            panel.orderOut(nil)
            if restoreSettings {
                SettingsWindowController.shared.resumeAfterPicker()
            }
        }

        guard animated else {
            finish()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Metrics.pickerFadeOutSeconds
            panel.animator().alphaValue = 0
        } completionHandler: {
            finish()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard window != nil, monitorResign else { return }
        Diagnostics.log("picker.resign")
        close(restoreSettings: true)
    }

    /// Put the panel next to the pointer, kept inside the screen.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let offset = Metrics.spacingS
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }

        var origin = NSPoint(
            x: mouse.x + offset,
            y: mouse.y - panel.frame.height - offset
        )
        origin.x = min(
            max(visible.minX + offset, origin.x),
            visible.maxX - panel.frame.width - offset
        )
        origin.y = min(
            max(visible.minY + offset, origin.y),
            visible.maxY - panel.frame.height - offset
        )
        panel.setFrameOrigin(origin)
    }
}
