import AppKit
import ScreenCaptureKit

/// Still images of the main window of each app. They live only while the switcher is open.
final class WindowPreviews {
    enum Preview {
        case loading
        case image(NSImage)
        /// The app has no window to show.
        case noWindow
    }

    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    private var task: Task<Void, Never>?

    /// Delivers on the main actor, in the order of `apps`: put the likeliest first.
    func load(_ apps: [pid_t], maxPixels: CGSize, deliver: @escaping @MainActor (pid_t, Preview) -> Void) {
        cancel()
        guard Self.isAllowed else { return }
        task = Task.detached(priority: .userInitiated) {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
            let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
            let main = Self.mainWindows()
            await withTaskGroup(of: Void.self) { group in
                for (index, app) in apps.enumerated() {
                    // A few at a time, so the first ones are not slowed down by the rest.
                    if index >= 3 { await group.next() }
                    if Task.isCancelled { break }
                    group.addTask {
                        guard let window = main[app].flatMap({ windows[$0] }) else { return await deliver(app, .noWindow) }
                        guard let image = await Self.capture(window, maxPixels), !Task.isCancelled else { return }
                        await deliver(app, .image(image))
                    }
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    private static func capture(_ window: SCWindow, _ maxPixels: CGSize) async -> NSImage? {
        let configuration = SCStreamConfiguration()
        let scale = min(maxPixels.width / window.frame.width, maxPixels.height / window.frame.height, 2)
        configuration.width = max(1, Int(window.frame.width * scale))
        configuration.height = max(1, Int(window.frame.height * scale))
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) else { return nil }
        return NSImage(cgImage: image, size: window.frame.size)
    }

    /// The front window of each app, or its largest one when none is on this desktop.
    private static func mainWindows() -> [pid_t: CGWindowID] {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        var best: [pid_t: (id: CGWindowID, visible: Bool, area: Double)] = [:]
        for info in list {
            guard info[kCGWindowLayer] as? Int == 0, info[kCGWindowAlpha] as? Double ?? 1 > 0,
                  let app = info[kCGWindowOwnerPID] as? pid_t, let id = info[kCGWindowNumber] as? CGWindowID,
                  let bounds = info[kCGWindowBounds] as? [String: Double],
                  let width = bounds["Width"], let height = bounds["Height"], width >= 160, height >= 120 else { continue }
            let visible = info[kCGWindowIsOnscreen] as? Bool ?? false
            // The list goes from front to back, so the first visible window wins.
            if let current = best[app], current.visible || (!visible && current.area >= width * height) { continue }
            best[app] = (id, visible, width * height)
        }
        return best.mapValues(\.id)
    }
}
