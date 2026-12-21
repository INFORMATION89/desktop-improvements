import AppKit
import SwiftUI

/// Compact "open this link in…" dialog with number-key shortcuts.
struct BrowserPickerView: View {
    let url: URL
    let browsers: [InstalledBrowser]
    let onPick: (InstalledBrowser) -> Void
    let onCancel: () -> Void

    @State private var highlighted = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacingS) {
            Text("Open link in")
                .font(.headline)
            Text(url.absoluteString)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            ForEach(
                Array(browsers.prefix(9).enumerated()),
                id: \.element.id
            ) { index, browser in
                Button {
                    onPick(browser)
                } label: {
                    HStack(spacing: Metrics.spacingS) {
                        Text("\(index + 1)")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(
                                width: Metrics.pickerKeyWidth,
                                alignment: .trailing
                            )
                        if let icon = icon(for: browser) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(
                                    width: Metrics.appIconSize,
                                    height: Metrics.appIconSize
                                )
                        }
                        Text(browser.name)
                        Spacer()
                        if index == highlighted {
                            Image(systemName: "return")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, Metrics.spacingS)
                    .padding(.vertical, Metrics.spacingXS)
                    .background(
                        index == highlighted
                            ? Color.accentColor.opacity(0.18)
                            : Color.clear,
                        in: RoundedRectangle(
                            cornerRadius: Metrics.carouselCorner,
                            style: .continuous
                        )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    if hovering {
                        highlighted = index
                    }
                }
            }

            Divider()
            Text("Press 1–9 to pick, arrow keys to move, Return to open, Escape to cancel.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(Metrics.spacingL)
        .frame(width: Metrics.pickerWidth)
        .focusable()
        .focused($focused)
        .onAppear {
            focused = true
            highlighted = 0
        }
        .onMoveCommand { direction in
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
            if let digit = Int(press.characters),
               digit >= 1,
               digit <= min(9, browsers.count) {
                onPick(browsers[digit - 1])
                return .handled
            }
            switch press.key {
            case .return:
                if browsers.indices.contains(highlighted) {
                    onPick(browsers[highlighted])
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

    private func icon(for browser: InstalledBrowser) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: browser.bundleID
        ) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

@MainActor
final class BrowserPickerWindowController {
    static let shared = BrowserPickerWindowController()

    private var window: NSPanel?

    func show(
        url: URL,
        browsers: [InstalledBrowser],
        onPick: @escaping (InstalledBrowser) -> Void
    ) {
        close()
        guard !browsers.isEmpty else { return }

        let view = BrowserPickerView(
            url: url,
            browsers: browsers,
            onPick: { [weak self] browser in
                onPick(browser)
                self?.close()
            },
            onCancel: { [weak self] in
                self?.close()
            }
        )
        let hosting = NSHostingController(rootView: view)
        let panel = NSPanel(contentViewController: hosting)
        panel.styleMask = [.titled, .fullSizeContentView]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .floating
        panel.isReleasedWhenClosed = false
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
