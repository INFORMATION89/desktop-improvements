import Foundation

/// Small append-only log for permission and focus troubleshooting.
/// Location: ~/Library/Application Support/DesktopImprovements/diagnostics.log
enum Diagnostics {
    static let logURL: URL = {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser
        return base
            .appendingPathComponent("DesktopImprovements")
            .appendingPathComponent("diagnostics.log")
    }()

    private static let queue = DispatchQueue(
        label: "dev.desktopimprovements.diagnostics",
        qos: .utility
    )

    static func log(_ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "\(timestamp) \(message)\n"
        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            let manager = FileManager.default
            try? manager.createDirectory(
                at: logURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if let handle = try? FileHandle(forWritingTo: logURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: logURL)
            }
        }
    }
}
