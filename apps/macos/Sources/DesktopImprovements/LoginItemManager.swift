import AppKit
import Combine
import Foundation
import ServiceManagement

/// Owns the macOS "launch at login" registration.
///
/// The fix for the AutoRaise bug lives here: registration is reconciled as
/// desired state on every launch and every settings change, the stored bundle
/// path is compared with the running bundle, and an approval request deep-links
/// straight into Login Items instead of silently doing nothing.
@MainActor
final class LoginItemManager: ObservableObject {
    enum Status: String, Equatable {
        case enabled
        case disabled
        case requiresApproval
        case notRegistered
        case unsupported

        var code: UInt32 {
            switch self {
            case .enabled: return 0
            case .disabled: return 1
            case .requiresApproval: return 2
            case .notRegistered: return 3
            case .unsupported: return 4
            }
        }

        var label: String {
            switch self {
            case .enabled: return "Enabled"
            case .disabled: return "Disabled"
            case .requiresApproval: return "Waiting for approval"
            case .notRegistered: return "Not registered"
            case .unsupported: return "Unsupported on this macOS"
            }
        }
    }

    enum Action: UInt32 {
        case none = 0
        case register
        case unregister
        case openSystemSettings
        case reRegister

        init(code: UInt32) {
            self = Action(rawValue: code) ?? .none
        }
    }

    @Published private(set) var status: Status = .notRegistered
    @Published var lastError: String?

    private let registeredPathKey = "LoginItemRegisteredPath"

    init() {
        refresh()
    }

    func refresh() {
        guard #available(macOS 13.0, *) else {
            status = .unsupported
            return
        }
        switch SMAppService.mainApp.status {
        case .enabled: status = .enabled
        case .requiresApproval: status = .requiresApproval
        case .notRegistered: status = .notRegistered
        case .notFound: status = .notRegistered
        @unknown default: status = .unsupported
        }
    }

    /// Idempotent desired-state reconcile.
    func reconcile(desired: Bool) {
        guard #available(macOS 13.0, *) else { return }
        refresh()

        let currentPath = Bundle.main.bundlePath
        let savedPath = UserDefaults.standard.string(forKey: registeredPathKey)
        let pathMatches = savedPath == nil || savedPath == currentPath
        let action = Core.loginPlan(desired: desired, status: status, pathMatches: pathMatches)
        let service = SMAppService.mainApp
        Diagnostics.log(
            "login.reconcile desired=\(desired) status=\(status.rawValue) path=\(pathMatches) action=\(action.rawValue)"
        )

        do {
            switch action {
            case .none:
                break
            case .register:
                try service.register()
                UserDefaults.standard.set(currentPath, forKey: registeredPathKey)
            case .unregister:
                try service.unregister()
                UserDefaults.standard.removeObject(forKey: registeredPathKey)
            case .reRegister:
                // The app moved or was reinstalled: replace the stale entry.
                try? service.unregister()
                try service.register()
                UserDefaults.standard.set(currentPath, forKey: registeredPathKey)
            case .openSystemSettings:
                openSystemSettings()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            Diagnostics.log("login.error \(error.localizedDescription)")
        }
        refresh()
        // SMAppService reports status asynchronously; check again shortly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refresh()
        }
    }

    func openSystemSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        ) else { return }
        NSWorkspace.shared.open(url)
    }
}
