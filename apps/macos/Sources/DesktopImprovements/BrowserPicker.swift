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
    @State private var hovered: Int?
    @State private var remember = false
    @State private var appeared = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: Metrics.spacingXS) {
                        ForEach(
                            Array(browsers.prefix(9).enumerated()),
                            id: \.element.id
                        ) { index, browser in
                            row(index: index, browser: browser)
                                .id(index)
                        }
                    }
                    .padding(Metrics.spacingM)
                }
                .onMoveCommand { direction in
                    switch direction {
                    case .up:
                        highlighted = max(0, highlighted - 1)
                    case .down:
                        highlighted = min(min(9, browsers.count) - 1, highlighted + 1)
                    default:
                        return
                    }
                    proxy.scrollTo(highlighted, anchor: .center)
                }
            }

            if url.host != nil {
                Toggle("Remember for this site", isOn: $remember)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .padding(.horizontal, Metrics.spacingM)
                    .padding(.bottom, Metrics.spacingS)
            }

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
            }
            .padding(.horizontal, Metrics.spacingM)
            .padding(.vertical, Metrics.spacingS)
        }
        .frame(width: Metrics.pickerWidth, height: Metrics.pickerHeight)
        .background(VisualEffect(material: .popover))
        .clipShape(
            RoundedRectangle(
                cornerRadius: Metrics.pickerCorner,
                style: .continuous
            )
        )
        .opacity(appeared ? 1 : 0)
        .scaleEffect(appeared ? 1 : 0.98)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
            withAnimation(.easeOut(duration: 0.15)) {
                appeared = true
            }
        }
        .onKeyPress { press in
            if let digit = Int(press.characters),
               digit >= 1,
               digit <= min(9, browsers.count) {
                onPick(browsers[digit - 1], remember)
                return .handled
            }
            switch press.key {
            case .return:
                if browsers.indices.contains(highlighted) {
                    onPick(browsers[highlighted], remember)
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

    private func row(index: Int, browser: InstalledBrowser) -> some View {
        let selected = index == highlighted
        return Button {
            onPick(browser, remember)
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
            .padding(.vertical, Metrics.spacingS)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(
                    cornerRadius: Metrics.pickerRowCorner,
                    style: .continuous
                )
                .fill(
                    selected
                        ? Color.accentColor
                        : (index == hovered ? Color.secondary.opacity(0.2) : Color.clear)
                )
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
            hovered = hovering ? index : nil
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
final class BrowserPickerWindowController {
    static let shared = BrowserPickerWindowController()

    private var window: NSPanel?

    func show(
        url: URL,
        browsers: [InstalledBrowser],
        onPick: @escaping (InstalledBrowser, Bool) -> Void
    ) {
        close()
        guard !browsers.isEmpty else { return }

        let view = BrowserPickerView(
            url: url,
            browsers: browsers,
            onPick: { [weak self] browser, remember in
                onPick(browser, remember)
                self?.close()
            },
            onCancel: { [weak self] in
                self?.close()
            }
        )
        let hosting = NSHostingController(rootView: view)
        let panel = NSPanel(contentViewController: hosting)
        panel.styleMask = [.titled]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.setContentSize(
            NSSize(width: Metrics.pickerWidth, height: Metrics.pickerHeight)
        )
        panel.center()

        window = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.orderOut(nil)
        window = nil
    }
}
