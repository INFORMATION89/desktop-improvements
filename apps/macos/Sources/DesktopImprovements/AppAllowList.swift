import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A reusable app allow-list: rows of real app icons and names plus an
/// "Add App…" button that opens the standard Finder-style app picker.
struct AppAllowList: View {
    @Binding var bundleIDs: [String]

    var body: some View {
        ForEach(bundleIDs, id: \.self) { bundleID in
            HStack(spacing: Metrics.spacingS) {
                if let icon = icon(for: bundleID) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: Metrics.appIconSize, height: Metrics.appIconSize)
                } else {
                    Image(systemName: "app")
                }
                Text(name(for: bundleID))
                Spacer()
                Text(bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(role: .destructive) {
                    bundleIDs.removeAll { $0 == bundleID }
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(name(for: bundleID))")
            }
        }

        Button("Add App…") {
            pickApps()
        }
    }

    private func pickApps() {
        let panel = NSOpenPanel()
        panel.title = "Add App"
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bundleID = Bundle(url: url)?.bundleIdentifier,
                  !bundleIDs.contains(bundleID)
            else { continue }
            bundleIDs.append(bundleID)
        }
    }

    private func appURL(for bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    private func name(for bundleID: String) -> String {
        guard let url = appURL(for: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }

    private func icon(for bundleID: String) -> NSImage? {
        guard let url = appURL(for: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
