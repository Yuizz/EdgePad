import AppKit

/// Transparent, click-through window that shows over every space, full-screen apps included.
final class OverlayPanel: NSPanel {
    private static let everywhere: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

    init(size: NSSize, level: NSWindow.Level) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        // The content draws its own shadow; the window's would lag behind the animation.
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        collectionBehavior = Self.everywhere
    }

    /// The window server can drop the "all spaces" mark of a long-lived window while AppKit still reports
    /// it, which leaves the window stuck on one desktop and missing over full-screen apps. Setting the
    /// same value again does nothing, so it is cleared first.
    func appear() {
        collectionBehavior = []
        collectionBehavior = Self.everywhere
        orderFrontRegardless()
    }
}
