/// What an app changes from the general configuration. A gesture that is not here works as in general;
/// one set to `none` is off.
public struct AppProfile: Codable, Equatable, Identifiable, Sendable {
    /// Bundle identifier.
    public var id: String
    public var name: String
    public var slides: [Zone: SlideAction] = [:]
    public var taps: [Zone: [Gesture: TapAction]] = [:]

    public init(id: String, name: String) { self.id = id; self.name = name }
}

/// `app` is a bundle identifier; nil is the general configuration.
extension Config {
    /// The configuration as `app` uses it.
    public func resolved(for app: String?) -> Config {
        guard let profile = profiles.first(where: { $0.id == app }) else { return self }
        var out = self
        out.slides.merge(profile.slides) { $1 }
        out.taps.merge(profile.taps) { $0.merging($1) { $1 } }
        return out
    }

    public func inherits(_ gesture: Gesture, on zone: Zone, app: String) -> Bool {
        guard let profile = profiles.first(where: { $0.id == app }) else { return true }
        return gesture == .slide ? profile.slides[zone] == nil : profile.taps[zone]?[gesture] == nil
    }

    public mutating func set(_ action: SlideAction, on zone: Zone, app: String?) {
        guard let app else { return slides[zone] = action }
        edit(app) { $0.slides[zone] = action }
    }

    public mutating func set(_ action: TapAction, for gesture: Gesture, on zone: Zone, app: String?) {
        guard let app else { return taps[zone, default: [:]][gesture] = action == .none ? nil : action }
        edit(app) { $0.taps[zone, default: [:]][gesture] = action }
    }

    public mutating func useGeneral(_ gesture: Gesture, on zone: Zone, app: String) {
        edit(app) {
            if gesture == .slide { $0.slides[zone] = nil } else { $0.taps[zone]?[gesture] = nil }
            if $0.taps[zone]?.isEmpty == true { $0.taps[zone] = nil }
        }
    }

    public mutating func addProfile(id: String, name: String) {
        if !profiles.contains(where: { $0.id == id }) { profiles.append(AppProfile(id: id, name: name)) }
    }

    public mutating func removeProfile(_ id: String) { profiles.removeAll { $0.id == id } }

    private mutating func edit(_ app: String, _ change: (inout AppProfile) -> Void) {
        if let index = profiles.firstIndex(where: { $0.id == app }) { change(&profiles[index]) }
    }
}

/// The app whose profile is in use. It only changes between gestures, so each one ends the way it began.
public struct FrontApp: Sendable {
    public private(set) var id: String?
    private var next: String?

    public init() {}

    /// Returns whether the profile in use changed.
    public mutating func activated(_ app: String, busy: Bool) -> Bool {
        next = app
        return settle(busy: busy)
    }

    public mutating func settle(busy: Bool) -> Bool {
        guard !busy, let next else { return false }
        self.next = nil
        guard next != id else { return false }
        id = next
        return true
    }
}
