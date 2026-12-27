import Foundation
import Testing
@testable import EdgePadCore

private let safari = "com.apple.Safari"

private func config(_ edit: (inout Config) -> Void = { _ in }) -> Config {
    var c = Config()
    c.addProfile(id: safari, name: "Safari")
    edit(&c)
    return c
}

@Test func anAppChangesOnlyWhatItsProfileSets() {
    let c = config { $0.set(.switchTab, on: .top, app: safari); $0.set(.appWindows, for: .doubleTap, on: .right, app: safari) }
    let used = c.resolved(for: safari)
    #expect(used.slides == [.left: .displayBrightness, .right: .volume, .top: .switchTab, .bottom: .switchApp])
    #expect(used.taps[.right] == [.doubleTap: .appWindows])
    #expect(used.taps[.bottom] == [.doubleTap: .playPause])
    // General and the other apps stay as they were.
    #expect(c.resolved(for: nil).slides == Config().slides)
    #expect(c.resolved(for: "com.other").taps == Config().taps)
}

@Test func gesturesOfOneZoneAreOverriddenSeparately() {
    let c = config { $0.set(.playPause, for: .tap, on: .right, app: safari) }
    #expect(c.resolved(for: safari).taps[.right] == [.tap: .playPause, .doubleTap: .mute])
    #expect(!c.inherits(.tap, on: .right, app: safari))
    #expect(c.inherits(.doubleTap, on: .right, app: safari) && c.inherits(.slide, on: .right, app: safari))
}

@Test func changingGeneralReachesAppsThatDoNotOverrideIt() {
    let c = config { $0.set(.zoom, on: .top, app: safari); $0.set(.seek, on: .left, app: nil); $0.set(.undoRedo, on: .top, app: nil) }
    #expect(c.resolved(for: safari).slides[.left] == .seek)
    #expect(c.resolved(for: safari).slides[.top] == .zoom)
}

@Test func anAppCanTurnAGestureOff() {
    let c = config { $0.set(SlideAction.none, on: .right, app: safari); $0.set(TapAction.none, for: .doubleTap, on: .right, app: safari) }
    #expect(c.resolved(for: safari).bindings[.right] == nil)
    #expect(c.bindings[.right] == [.slide, .doubleTap])
}

@Test func goingBackToGeneralForgetsTheOverride() {
    var c = config { $0.set(.zoom, on: .top, app: safari); $0.set(.mute, for: .tap, on: .top, app: safari) }
    c.useGeneral(.slide, on: .top, app: safari); c.useGeneral(.tap, on: .top, app: safari)
    #expect(c == config())
}

@Test func anAppHasOneProfileAndCanBeRemoved() {
    var c = config { $0.set(.zoom, on: .top, app: safari) }
    c.addProfile(id: safari, name: "Safari")
    #expect(c.profiles.count == 1 && c.resolved(for: safari).slides[.top] == .zoom)
    c.removeProfile(safari)
    #expect(c == Config())
}

@Test func profilesSurviveSavingAndOldFilesHaveNone() throws {
    let c = config { $0.set(.zoom, on: .top, app: safari); $0.set(TapAction.none, for: .doubleTap, on: .right, app: safari) }
    #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c)) == c)
    #expect(try JSONDecoder().decode(Config.self, from: Data("{}".utf8)).profiles.isEmpty)
}

/// Runs the steps and returns, for each one, whether the profile changed and which app is in use.
private func follow(_ steps: [(app: String?, busy: Bool)]) -> [String] {
    var front = FrontApp()
    return steps.map { step in
        let changed = step.app.map { front.activated($0, busy: step.busy) } ?? front.settle(busy: step.busy)
        return "\(changed ? "now" : "still") \(front.id ?? "-")"
    }
}

@Test func theProfileWaitsForTheGestureToEnd() {
    #expect(follow([("a", false), ("b", true), (nil, true), (nil, false), (nil, false)])
        == ["now a", "still a", "still a", "now b", "still b"])
}

@Test func leavingAndComingBackDuringAGestureChangesNothing() {
    #expect(follow([("a", false), ("b", true), ("a", true), (nil, false)]) == ["now a", "still a", "still a", "still a"])
}
