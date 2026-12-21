import AppKit
import SwiftUI

/// Owns a single retained Settings window.
///
/// The SwiftUI `Settings` scene can be dismissed by the system when another
/// app (System Settings) takes over. A plain `NSWindow` with
/// `isReleasedWhenClosed = false` stays alive: closing it only orders it out,
/// and `show` brings the same window back.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?
    private var suspendedForPicker = false
    private var control: NSSegmentedControl?
    private let selection = SettingsSelection()

    func show(app: AppState) {
        if window == nil {
            create(app: app)
        }
        // Accessory apps cannot reliably take the menu bar. Become a regular
        // app while Settings is open so the app menu appears at the left, then
        // return to accessory when the window closes.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Keep Settings out of the way while the browser picker is in front.
    func suspendForPicker() {
        guard let window, window.isVisible else { return }
        suspendedForPicker = true
        window.orderOut(nil)
    }

    func resumeAfterPicker() {
        guard suspendedForPicker else { return }
        suspendedForPicker = false
        window?.orderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    private func create(app: AppState) {
        let hosting = NSHostingController(
            rootView: SettingsView(selection: selection)
                .environmentObject(app)
        )
        let window = NSWindow(contentViewController: hosting)
        window.title = "Desktop Improvements"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.setContentSize(
            NSSize(width: Metrics.windowDefaultWidth, height: Metrics.windowDefaultHeight)
        )
        window.contentMinSize = NSSize(
            width: Metrics.windowMinWidth,
            height: Metrics.windowMinHeight
        )
        window.center()
        window.delegate = self

        let control = NSSegmentedControl(
            labels: SettingsPane.allCases.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(paneChanged(_:))
        )
        control.segmentStyle = .automatic
        control.selectedSegment = SettingsPane.allCases.firstIndex(of: selection.pane) ?? 0
        self.control = control

        let toolbar = NSToolbar(identifier: "SettingsToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.centeredItemIdentifier = .settingsPanes
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        self.window = window
    }

    @objc private func paneChanged(_ sender: NSSegmentedControl) {
        let index = sender.selectedSegment
        guard SettingsPane.allCases.indices.contains(index) else { return }
        selection.pane = SettingsPane.allCases[index]
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.settingsPanes]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.settingsPanes]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard itemIdentifier == .settingsPanes, let control else { return nil }
        let item = NSToolbarItem(itemIdentifier: .settingsPanes)
        item.view = control
        item.label = "Settings panes"
        return item
    }
}

private extension NSToolbarItem.Identifier {
    static let settingsPanes = NSToolbarItem.Identifier("SettingsPanes")
}
