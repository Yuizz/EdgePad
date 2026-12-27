/// Something a slide along an edge can control.
public enum SlideAction: String, Codable, CaseIterable, Sendable {
    case none
    case volume, displayBrightness, keyboardBrightness, micVolume
    case seek, skipTrack
    case switchApp
    case zoom, switchTab, switchSpace, undoRedo

    /// Shows a list and runs the highlighted item when the finger lifts.
    public var isPicker: Bool { self == .switchApp }

    /// Actions with a 0...1 level; the rest repeat a discrete step.
    public var level: LevelKind? {
        switch self {
        case .volume: .volume
        case .displayBrightness: .displayBrightness
        case .keyboardBrightness: .keyboardBrightness
        case .micVolume: .micVolume
        default: nil
        }
    }

    /// Finger travel per step in millimeters. Coarser for actions that are annoying to overshoot.
    var stepLength: Double {
        switch self {
        case .skipTrack, .switchSpace: 25
        case .switchTab: 14
        default: 9
        }
    }
}

public enum LevelKind: String, CaseIterable, Sendable {
    case volume, displayBrightness, keyboardBrightness, micVolume
}

/// Something a tap, double tap or long press can run.
public enum TapAction: Codable, Hashable, Sendable {
    case none
    case playPause, nextTrack, previousTrack
    case mute, micMute
    case missionControl, showDesktop, appWindows
    case screenshotArea, screenshotTools
    case lockScreen, displaySleep
    /// Toggles; nil keeps the Mac awake until it is turned off.
    case keepAwake(minutes: Int?)
    case openApp(path: String)
    case runShortcut(name: String)
    case openURL(String)
    case keystroke(KeyCombo)

    public static let simple: [TapAction] = [
        .none, .playPause, .nextTrack, .previousTrack, .mute, .micMute,
        .missionControl, .showDesktop, .appWindows, .screenshotArea, .screenshotTools,
        .lockScreen, .displaySleep,
    ]
}

public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    /// Raw `CGEventFlags`.
    public var flags: UInt64
    public var label: String
    public init(keyCode: UInt16, flags: UInt64, label: String) {
        self.keyCode = keyCode; self.flags = flags; self.label = label
    }
}
