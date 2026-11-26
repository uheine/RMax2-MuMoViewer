import AppKit
import MetalKit

/// Randloses Vollbildfenster auf dem Monitor der Brille.
@MainActor
final class HeadsetWindow {
    private var window: NSWindow?
    let view: MTKView

    init(device: MTLDevice) {
        view = MTKView(frame: .zero, device: device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    }

    func show(on screen: NSScreen) {
        hide()
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.contentView = view
        w.setFrame(screen.frame, display: true)
        view.preferredFramesPerSecond = screen.maximumFramesPerSecond
        w.orderFrontRegardless()
        window = w
    }

    /// Passt das Fenster an, wenn sich Auflösung oder Bildrate der Brille ändern.
    func follow(_ screen: NSScreen) {
        guard let window, window.frame != screen.frame || view.preferredFramesPerSecond != screen.maximumFramesPerSecond else { return }
        window.setFrame(screen.frame, display: true)
        view.preferredFramesPerSecond = screen.maximumFramesPerSecond
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
    }
}
