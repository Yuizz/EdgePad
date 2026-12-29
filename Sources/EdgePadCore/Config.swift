import Foundation

/// How eagerly touches that look like a resting palm are ignored.
public enum PalmRejection: String, Codable, CaseIterable, Sendable {
    case low, normal, high

    /// Seconds without touches after the last key press.
    public var typingPause: Double {
        switch self {
        case .low: 0.4
        case .normal: 1.1
        case .high: 1.6
        }
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var enabled = true
    public var bandWidth = 7.0
    public var cornerSize = 13.0
    public var sensitivity = 1.0
    /// Slow slides change levels less, to land on an exact value.
    public var fineControl = true
    public var palmRejection = PalmRejection.normal
    public var haptics = true
    public var showHUD = true
    public var checksForUpdates = true
    public var slides: [Zone: SlideAction] = [
        .left: .displayBrightness, .right: .volume, .top: .keyboardBrightness, .bottom: .switchApp,
    ]
    public var taps: [Zone: [Gesture: TapAction]] = [
        .right: [.doubleTap: .mute],
        .bottom: [.doubleTap: .playPause],
        .topLeft: [.longPress: .missionControl],
        .topRight: [.longPress: .screenshotArea],
        .bottomLeft: [.doubleTap: .previousTrack],
        .bottomRight: [.doubleTap: .nextTrack],
    ]

    /// In the order they were added.
    public var profiles: [AppProfile] = []

    public init() {}

    public static var defaults: Config { Config() }

    /// Gestures that do something, per zone.
    public var bindings: [Zone: Set<Gesture>] {
        guard enabled else { return [:] }
        var out: [Zone: Set<Gesture>] = [:]
        for zone in Zone.allCases {
            let active = zone.gestures.filter { gesture in
                gesture == .slide
                    ? slides[zone, default: .none] != .none
                    : taps[zone]?[gesture, default: .none] ?? .none != .none
            }
            if !active.isEmpty { out[zone] = Set(active) }
        }
        return out
    }

    /// Missing keys keep their default, so files from older versions still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            value = try c.decodeIfPresent(T.self, forKey: key) ?? value
        }
        try read(.enabled, &enabled)
        try read(.bandWidth, &bandWidth)
        try read(.cornerSize, &cornerSize)
        try read(.sensitivity, &sensitivity)
        try read(.fineControl, &fineControl)
        try read(.palmRejection, &palmRejection)
        try read(.haptics, &haptics)
        try read(.showHUD, &showHUD)
        try read(.checksForUpdates, &checksForUpdates)
        try read(.slides, &slides)
        try read(.taps, &taps)
        try read(.profiles, &profiles)
    }
}

public struct ConfigStore {
    public let url: URL
    public init(url: URL) { self.url = url }

    /// Falls back to the defaults; an unreadable file is kept next to it as `.corrupt`.
    public func load() -> Config {
        guard let data = try? Data(contentsOf: url) else { return .defaults }
        if let config = try? JSONDecoder().decode(Config.self, from: data) { return config }
        try? data.write(to: url.appendingPathExtension("corrupt"))
        return .defaults
    }

    public func save(_ config: Config) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: url, options: .atomic)
    }
}
