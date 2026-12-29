import AppKit
import EdgePadCore
import SwiftUI

/// `--check-hardware`: writes every level back to itself and lists what this Mac supports.
func checkHardware() {
    let levels = Levels()
    for kind in LevelKind.allCases {
        guard let before = levels.level(kind) else { print("\(kind.rawValue): unavailable"); continue }
        levels.setLevel(kind, before)
        let after = levels.level(kind) ?? -1
        print("\(kind.rawValue): \(before) -> \(after) \(abs(after - before) < 0.02 ? "ok" : "MISMATCH")")
    }
    print("output mute: \(Audio.output.muted.map(String.init) ?? "unavailable"), input mute: \(Audio.input.muted.map(String.init) ?? "unavailable")")
    let touchpad = Touchpad()
    touchpad.restart()
    print("trackpads: \(touchpad.deviceIDs.count)")
    touchpad.stop()
    print("accessibility: \(AXIsProcessTrusted())")
}

/// `--check-update [version]`: asks GitHub as if this were that version, without announcing anything.
func checkUpdate(as version: String?) {
    let updates = version.map { UpdateChecker(current: Version($0)) } ?? UpdateChecker()
    updates.isEnabled = { false }
    var finished = false
    updates.check { print($0); finished = true }
    while !finished { RunLoop.main.run(until: .now + 0.05) }
}

/// `--snapshot <dir>`: renders the interface to PNG files, without touching the user's configuration.
func snapshot(to directory: URL) {
    let model = AppModel(store: ConfigStore(url: directory.appending(path: "config.json")))
    // The longest titles, to catch text that does not fit.
    let longTitles = AppModel(store: ConfigStore(url: directory.appending(path: "long.json")))
    longTitles.selectedZone = .bottom
    longTitles.config.slides[.bottom] = SlideAction.allCases.max { $0.title.count < $1.title.count }
    longTitles.config.taps[.bottom] = [
        .tap: TapAction.simple.max { $0.title.count < $1.title.count }!,
        .doubleTap: .keepAwake(minutes: 30), .longPress: .runShortcut(name: "Un atajo con un nombre larguísimo"),
    ]
    longTitles.keepAwake.start(minutes: 90)
    defer { longTitles.keepAwake.stop() }
    let profiles = AppModel(store: ConfigStore(url: directory.appending(path: "profiles.json")))
    for (id, name) in [("com.apple.Safari", "Safari"), ("com.apple.QuickTimePlayerX", "QuickTime Player")] { profiles.config.addProfile(id: id, name: name) }
    profiles.config.set(.switchTab, on: .top, app: "com.apple.Safari")
    profiles.config.set(SlideAction.none, on: .left, app: "com.apple.Safari")
    profiles.editedApp = "com.apple.Safari"
    profiles.selectedZone = .top
    let outdated = AppModel(store: ConfigStore(url: directory.appending(path: "outdated.json")), updates: .sample("0.10.12"))
    let hud = VStack(spacing: 0) {
        ForEach([
            HUDContent.level(.volume, 0.6), .level(.displayBrightness, 0.3), .level(.keyboardBrightness, 1), .level(.volume, 0),
            .keepAwake(from: nil, chosen: 3),
            HUDContent(symbol: "arrow.down.circle.fill", text: "EdgePad 0.10.12 disponible"),
            HUDContent(symbol: SlideAction.seek.stepSymbol(1), text: SlideAction.seek.stepTitle(1)),
        ], id: \.symbol) { HUDCard(content: $0).padding(8) }
    }
    let views: [(String, AnyView)] = [
        ("hud", AnyView(hud.frame(width: 360))),
        ("switcher", AnyView(SwitcherView(state: .sample(preview: nil)).frame(width: 1400, height: SwitcherView.height))),
        ("switcher-window", AnyView(SwitcherView(state: .sample(preview: NSImage(contentsOf: directory.appending(path: "settings-zones-light.png"))))
            .frame(width: 1400, height: SwitcherView.height))),
        ("panel", AnyView(QuickPanel(model: model) {})),
        ("panel-update", AnyView(QuickPanel(model: outdated) {})),
        ("panel-app", AnyView(QuickPanel(model: profiles) {})),
        ("settings-app", AnyView(SettingsView(model: profiles, page: .zones))),
        ("menu-bar", AnyView(Image(nsImage: StatusItem.ridges).renderingMode(.template).padding(8))),
        ("permissions", AnyView(PermissionGuideView(model: model) {})),
        ("permissions-asked", AnyView(PermissionGuideView(model: model, asked: [.accessibility, .screenRecording]) {})),
        ("panel-long", AnyView(QuickPanel(model: longTitles) {})),
    ] + SettingsView.Page.allCases.map { ("settings-\($0.rawValue)", AnyView(SettingsView(model: model, page: $0))) }
    for scheme in [NSAppearance.Name.aqua, .darkAqua] {
        for (name, view) in views {
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
            host.appearance = NSAppearance(named: scheme)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.3)
            guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: image)
            let file = "\(name)-\(scheme == .aqua ? "light" : "dark").png"
            try? image.representation(using: .png, properties: [:])?.write(to: directory.appending(path: file))
        }
    }
}

/// `--listen <seconds>`: prints what the trackpad reports, to verify the undocumented touch layout.
func listen(seconds: TimeInterval) {
    let touchpad = Touchpad()
    var frames = 0, sizes: [Double] = [], xs: [Double] = [], ys: [Double] = [], most = 0
    touchpad.onFrame = { _, frame in
        frames += 1
        most = max(most, frame.contacts.count)
        for contact in frame.contacts {
            sizes.append(contact.majorAxis); xs.append(contact.position.x); ys.append(contact.position.y)
        }
    }
    touchpad.restart()
    RunLoop.main.run(until: .now + seconds)
    touchpad.stop()
    func range(_ v: [Double]) -> String { v.isEmpty ? "-" : String(format: "%.1f...%.1f", v.min()!, v.max()!) }
    print("frames: \(frames), most fingers: \(most), x mm: \(range(xs)), y mm: \(range(ys)), size mm: \(range(sizes))")
}

/// `--check-guide`: opens the permission guide for a moment and prints how far it is from the center.
func checkPermissionGuide() {
    NSApplication.shared.setActivationPolicy(.accessory)
    let store = ConfigStore(url: FileManager.default.temporaryDirectory.appending(path: "guide-\(UUID().uuidString).json"))
    let guide = PermissionGuide(model: AppModel(store: store))
    guide.open()
    RunLoop.main.run(until: .now + 1.5)
    guard let frame = guide.frame, let screen = NSScreen.main?.visibleFrame else { return print("no window") }
    print("guide \(frame), visible area \(screen)")
    print("horizontal offset \(frame.midX - screen.midX), fully visible \(screen.contains(frame))")
}
