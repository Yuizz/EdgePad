import AppKit
import EdgePadCore

/// Runs the discrete actions on the system.
final class Performer: ActionPerforming {
    let keepAwake = KeepAwake()
    let switcher = AppSwitcher()
    /// When EdgePad last sent keys, so they are not mistaken for typing.
    private(set) var lastKeySent: TimeInterval = 0
    /// Input level to restore on microphones that have no mute switch.
    private var micLevelBeforeMute: Double?

    func perform(_ action: TapAction) {
        switch action {
        case .none: break
        case .playPause: mediaKey(16)
        case .nextTrack: mediaKey(17)
        case .previousTrack: mediaKey(18)
        case .mute: if let muted = Audio.output.muted { Audio.output.muted = !muted }
        case .micMute: toggleMicrophone()
        case .missionControl: dock("com.apple.expose.awake")
        case .showDesktop: dock("com.apple.showdesktop.awake")
        case .appWindows: dock("com.apple.expose.front.awake")
        case .screenshotArea: key(21, [.maskCommand, .maskShift])
        case .screenshotTools: key(23, [.maskCommand, .maskShift])
        case .lockScreen: lock()
        case .displaySleep: run("/usr/bin/pmset", ["displaysleepnow"])
        case .keepAwake(let minutes): keepAwake.isActive ? keepAwake.stop() : keepAwake.start(minutes: minutes)
        case .openApp(let path):
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
        case .runShortcut(let name): run("/usr/bin/shortcuts", ["run", name])
        case .openURL(let text):
            if let url = URL(string: text.contains("://") ? text : "https://" + text) { NSWorkspace.shared.open(url) }
        case .keystroke(let combo): key(combo.keyCode, CGEventFlags(rawValue: combo.flags))
        }
    }

    func step(_ action: SlideAction, direction: Int) {
        let forward = direction > 0
        let arrow: UInt16 = forward ? 124 : 123
        switch action {
        case .seek: key(arrow, [.maskSecondaryFn, .maskNumericPad])
        case .skipTrack: mediaKey(forward ? 17 : 18)
        case .zoom: key(forward ? 24 : 27, .maskCommand)
        case .switchTab: key(48, forward ? .maskControl : [.maskControl, .maskShift])
        case .switchSpace: key(arrow, [.maskControl, .maskSecondaryFn, .maskNumericPad])
        case .undoRedo: key(6, forward ? [.maskCommand, .maskShift] : .maskCommand)
        case .none, .volume, .displayBrightness, .keyboardBrightness, .micVolume, .switchApp: break
        }
    }

    /// Only right after it was turned on; the same gesture also turns it off.
    func choiceCount(for action: TapAction) -> Int {
        guard case .keepAwake(let minutes) = action, keepAwake.isActive else { return 0 }
        return KeepAwake.choices(startingAt: minutes).count
    }

    func choose(_ index: Int, for action: TapAction) {
        guard case .keepAwake(let minutes) = action else { return }
        keepAwake.start(minutes: KeepAwake.choices(startingAt: minutes)[index])
    }

    func beginPicking(_ action: SlideAction) -> PickerStart? { switcher.open() }
    func pick(_ action: SlideAction, selected: Int) { switcher.select(selected) }
    func endPicking(_ action: SlideAction, commit: Bool) { switcher.close(commit: commit) }

    /// Text for toggles, read after they ran.
    func status(of action: TapAction) -> String? {
        switch action {
        case .mute: Audio.output.muted.map { $0 ? "Sonido silenciado" : "Sonido activado" } ?? "Esta salida no se puede silenciar"
        case .micMute: isMicrophoneMuted ? "Micrófono silenciado" : "Micrófono activado"
        case .keepAwake: keepAwake.isActive ? "Mac activa: \(keepAwake.summary)" : "Reposo normal"
        default: nil
        }
    }

    static func needsAccessibility(_ action: TapAction) -> Bool {
        switch action {
        case .playPause, .nextTrack, .previousTrack, .screenshotArea, .screenshotTools, .keystroke: true
        default: false
        }
    }

    private var isMicrophoneMuted: Bool { Audio.input.muted ?? (micLevelBeforeMute != nil) }

    private func toggleMicrophone() {
        if let muted = Audio.input.muted {
            Audio.input.muted = !muted
        } else if let previous = micLevelBeforeMute {
            Audio.input.volume = previous
            micLevelBeforeMute = nil
        } else if let level = Audio.input.volume {
            micLevelBeforeMute = level
            Audio.input.volume = 0
        }
    }

    private func lock() {
        if let lock = privateSymbol("login", "SACLockScreenImmediate", as: (@convention(c) () -> Int32).self) {
            _ = lock()
        } else {
            key(12, [.maskCommand, .maskControl])
        }
    }

    private func dock(_ notification: String) {
        typealias Send = @convention(c) (CFString, Int32) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") else { return }
        _ = unsafeBitCast(symbol, to: Send.self)(notification as CFString, 0)
    }

    private func run(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
    }

    private func key(_ code: UInt16, _ flags: CGEventFlags) {
        lastKeySent = ProcessInfo.processInfo.systemUptime
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cgSessionEventTap)
        }
    }

    /// Same events as the media keys, so they reach whatever app is playing.
    private func mediaKey(_ code: Int) {
        for state in [0xA, 0xB] {
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: code << 16 | state << 8, data2: -1
            )?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
