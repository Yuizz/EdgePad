import AppKit
import EdgePadCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = AppModel(store: ConfigStore(url: .applicationSupportDirectory.appending(path: "EdgePad/config.json")))
    private var statusItem: StatusItem?
    private var window: NSWindow?
    private lazy var permissionGuide = PermissionGuide(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItem(model: model) { [weak self] in self?.openSettings() }
        model.openPermissionGuide = { [weak self] in self?.permissionGuide.open() }
        model.start()
        permissionGuide.openIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) { model.stop() }

    /// Opening the app again from Finder shows the settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    private func openSettings() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Ajustes de EdgePad"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        model.fingerViewers.insert(ObjectIdentifier(self))
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { model.fingerViewers.remove(ObjectIdentifier(self)) }
}

let app = NSApplication.shared
let arguments = CommandLine.arguments
if arguments.contains("--check-hardware") {
    checkHardware()
} else if let index = arguments.firstIndex(of: "--check-update") {
    checkUpdate(as: arguments.count > index + 1 ? arguments[index + 1] : nil)
} else if arguments.contains("--check-guide") {
    checkPermissionGuide()
} else if arguments.contains("--bench") {
    InterfaceBenchmark.run()
} else if let index = arguments.firstIndex(of: "--snapshot"), arguments.count > index + 1 {
    snapshot(to: URL(fileURLWithPath: arguments[index + 1]))
} else if let index = arguments.firstIndex(of: "--listen") {
    listen(seconds: arguments.count > index + 1 ? Double(arguments[index + 1]) ?? 10 : 10)
} else {
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
