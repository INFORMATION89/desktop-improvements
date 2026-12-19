import AppKit
import SwiftUI

/// Behind-window material for macOS 14, where `.containerBackground(...,
/// for: .window)` is not available yet. On macOS 15+ the window background is
/// set by SwiftUI directly.
struct GlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
    }
}

/// Makes the hosting window transparent so the material can show through.
private struct WindowTransparency: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { configure(view.window) }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
    }
}

extension View {
    /// Glass window background that also works before macOS 15.
    func glassWindowBackground() -> some View {
        background {
            ZStack {
                GlassBackground().ignoresSafeArea()
                WindowTransparency().frame(width: 0, height: 0)
            }
        }
    }
}
