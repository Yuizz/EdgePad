import Foundation
import Testing
@testable import EdgePadCore

private final class Fake: LevelControlling, ActionPerforming {
    var values: [LevelKind: Double] = [.volume: 0.5, .displayBrightness: 0.5, .keyboardBrightness: 0.5, .micVolume: 0.5]
    var performed: [TapAction] = []
    var steps: [Int] = []
    func level(_ kind: LevelKind) -> Double? { values[kind] }
    /// Real hardware rounds to coarse steps, so the fake does too.
    func setLevel(_ kind: LevelKind, _ value: Double) { values[kind] = (value * 16).rounded() / 16 }
    func perform(_ action: TapAction) { performed.append(action) }
    func step(_ action: SlideAction, direction: Int) { steps.append(direction) }

    var choices = 0
    var chosen: [Int] = []
    func choiceCount(for action: TapAction) -> Int { choices }
    func choose(_ index: Int, for action: TapAction) { chosen.append(index) }

    var picker: PickerStart?
    var began = 0
    var selected: [Int] = []
    var commits: [Bool] = []
    func beginPicking(_ action: SlideAction) -> PickerStart? { began += 1; return picker }
    func pick(_ action: SlideAction, selected: Int) { self.selected.append(selected) }
    func endPicking(_ action: SlideAction, commit: Bool) { commits.append(commit) }
}

private func make(_ edit: (inout Config) -> Void) -> (ActionDispatcher, Fake) {
    var c = Config(); c.slides = [:]; c.taps = [:]
    edit(&c)
    let fake = Fake()
    return (ActionDispatcher(config: c, levels: fake, performer: fake), fake)
}

@Test(arguments: [
    (SlideAction.volume, LevelKind.volume), (.displayBrightness, .displayBrightness),
    (.keyboardBrightness, .keyboardBrightness), (.micVolume, .micVolume),
])
func levelsFollowTheFingerAndClamp(action: SlideAction, kind: LevelKind) {
    let (d, fake) = make { $0.slides[.right] = action }
    d.handle(.began(.right)); d.handle(.slide(.right, 17.5))
    #expect(fake.values[kind] == 0.75)
    d.handle(.slide(.right, 500))
    #expect(fake.values[kind] == 1)
    d.handle(.slide(.right, -500))
    #expect(fake.values[kind] == 0)
}

@Test func tinyMovementsAddUpDespiteHardwareRounding() {
    let (d, fake) = make { $0.slides[.right] = .volume }
    d.handle(.began(.right))
    for _ in 0..<175 { d.handle(.slide(.right, 0.1)) }
    #expect(fake.values[.volume] == 0.75)
}

@Test func eachGestureStartsFromTheCurrentLevel() {
    let (d, fake) = make { $0.slides[.right] = .volume }
    d.handle(.began(.right)); d.handle(.slide(.right, 500)); d.handle(.ended(.right, tapped: false))
    fake.values[.volume] = 0.25
    d.handle(.began(.right)); d.handle(.slide(.right, 17.5))
    #expect(fake.values[.volume] == 0.5)
}

@Test func sensitivityScalesTravel() {
    let (d, fake) = make { $0.slides[.right] = .volume; $0.sensitivity = 2 }
    d.handle(.began(.right)); d.handle(.slide(.right, 17.5))
    #expect(fake.values[.volume] == 1)
}

@Test func missingHardwareIsReported() {
    let (d, fake) = make { $0.slides[.top] = .keyboardBrightness }
    fake.values[.keyboardBrightness] = nil
    var seen: [Feedback] = []
    d.onFeedback = { seen.append($0) }
    d.handle(.began(.top)); d.handle(.slide(.top, 10)); d.handle(.slide(.top, 10))
    #expect(seen == [.unavailable(.keyboardBrightness)])
}

@Test func steppedActionsRepeatByDistance() {
    let (d, fake) = make { $0.slides[.bottom] = .seek }
    d.handle(.began(.bottom))
    for _ in 0..<20 { d.handle(.slide(.bottom, 1)) }
    #expect(fake.steps == [1, 1])
    for _ in 0..<12 { d.handle(.slide(.bottom, -1)) }
    #expect(fake.steps == [1, 1, -1])
}

@Test func tapsRunOnlyTheirOwnAction() {
    let (d, fake) = make { $0.taps = [.topLeft: [.tap: .playPause, .longPress: .lockScreen]] }
    d.handle(.trigger(.topLeft, .longPress))
    d.handle(.trigger(.topLeft, .doubleTap)); d.handle(.trigger(.right, .tap))
    #expect(fake.performed == [.lockScreen])
}

@Test func bindingsSkipWhatDoesNothing() {
    var c = Config(); c.slides = [.left: .volume, .right: .none, .topLeft: .volume]
    c.taps = [.left: [.tap: .none, .doubleTap: .mute]]
    #expect(c.bindings == [.left: [.slide, .doubleTap]])
    c.enabled = false
    #expect(c.bindings.isEmpty)
}

@Test func defaultEdges() {
    let c = Config.defaults
    #expect(c.slides == [.left: .displayBrightness, .right: .volume, .top: .keyboardBrightness, .bottom: .switchApp])
}

private func tempStore() -> ConfigStore {
    ConfigStore(url: FileManager.default.temporaryDirectory.appending(path: "EdgePadTests-\(UUID())/config.json"))
}

@Test func configSurvivesARestart() throws {
    let store = tempStore()
    var c = Config.defaults
    c.sensitivity = 1.7
    c.taps[.bottomRight] = [.tap: .openApp(path: "/Applications/Safari.app"), .longPress: .keystroke(KeyCombo(keyCode: 40, flags: 1 << 20, label: "⌘K"))]
    try store.save(c)
    #expect(ConfigStore(url: store.url).load() == c)
}

@Test func missingFileLoadsDefaults() { #expect(tempStore().load() == .defaults) }

@Test func corruptFileLoadsDefaultsAndIsKept() throws {
    let store = tempStore()
    try store.save(.defaults)
    try Data("{nope".utf8).write(to: store.url)
    #expect(store.load() == .defaults)
    let backup = store.url.appendingPathExtension("corrupt")
    #expect(try String(contentsOf: backup, encoding: .utf8) == "{nope")
}

@Test func olderFilesWithMissingKeysKeepTheirValues() throws {
    let store = tempStore()
    try store.save(.defaults)
    try Data(#"{"sensitivity": 2, "slides": {"left": "zoom"}}"#.utf8).write(to: store.url)
    let c = store.load()
    #expect(c.sensitivity == 2)
    #expect(c.slides == [.left: .zoom])
    #expect(c.bandWidth == Config.defaults.bandWidth)
}

// MARK: Pickers

private func makePicker(count: Int, index: Int) -> (ActionDispatcher, Fake) {
    let (d, fake) = make { $0.slides[.bottom] = .switchApp }
    fake.picker = PickerStart(count: count, index: index)
    d.handle(.began(.bottom))
    return (d, fake)
}

@Test func pickerOpensOnSlideNotOnTouch() {
    let (d, fake) = makePicker(count: 5, index: 2)
    #expect(fake.began == 0)
    d.handle(.slide(.bottom, 0.1)); d.handle(.slide(.bottom, 0.1))
    #expect(fake.began == 1)
    #expect(fake.selected.last == 2)
}

@Test(arguments: [(12.0, 3), (24, 4), (500, 4), (-12, 1), (-500, 0)])
func pickerFollowsTheFingerAndStopsAtTheEnds(distance: Double, expected: Int) {
    let (d, fake) = makePicker(count: 5, index: 2)
    d.handle(.slide(.bottom, distance)); d.handle(.ended(.bottom, tapped: false))
    #expect(fake.selected.last == expected)
    #expect(fake.commits == [true])
}

@Test func pickerRespondsAtOnceWhenTurningBackFromAnEnd() {
    let (d, fake) = makePicker(count: 5, index: 2)
    d.handle(.slide(.bottom, 500)); d.handle(.slide(.bottom, -12))
    #expect(fake.selected.last == 3)
}

@Test func everyItemIsReachableOnOneStroke() {
    let (d, fake) = makePicker(count: 20, index: 0)
    d.handle(.slide(.bottom, 95))
    #expect(fake.selected.last == 19)
}

@Test func aShakyFingerDoesNotFlickerBetweenItems() {
    let (d, fake) = makePicker(count: 5, index: 2)
    d.handle(.slide(.bottom, 6.2))
    for _ in 0..<10 { d.handle(.slide(.bottom, -0.6)); d.handle(.slide(.bottom, 0.6)) }
    #expect(Set(fake.selected).count == 1)
}

@Test func abortedPickerDoesNotSwitch() {
    let (d, fake) = makePicker(count: 5, index: 2)
    d.handle(.slide(.bottom, 12)); d.handle(.slideAborted(.bottom)); d.handle(.ended(.bottom, tapped: false))
    #expect(fake.commits == [false])
}

@Test func pickerFeedsBackOncePerItem() {
    let (d, fake) = makePicker(count: 5, index: 0)
    var seen: [Feedback] = []
    d.onFeedback = { seen.append($0) }
    for _ in 0..<26 { d.handle(.slide(.bottom, 1)) }
    #expect(fake.selected.last == 2)
    #expect(seen == [.step(.switchApp, 1), .step(.switchApp, 1)])
}

@Test func emptyPickerDoesNothing() {
    let (d, fake) = makePicker(count: 0, index: 0)
    fake.picker = nil
    d.handle(.slide(.bottom, 20)); d.handle(.slide(.bottom, 20)); d.handle(.ended(.bottom, tapped: false))
    #expect(fake.began == 1 && fake.selected.isEmpty && fake.commits.isEmpty)
}

@Test func keepAwakeFromOlderFilesHasNoLimit() throws {
    let old = try JSONDecoder().decode(TapAction.self, from: Data(#"{"keepAwake":{}}"#.utf8))
    #expect(old == .keepAwake(minutes: nil))
    let timed = TapAction.keepAwake(minutes: 30)
    #expect(try JSONDecoder().decode(TapAction.self, from: JSONEncoder().encode(timed)) == timed)
}

// MARK: Choosing a value while holding

private func hold(_ choices: Int, _ distances: [Double]) -> (Fake, [Feedback]) {
    let (d, fake) = make { $0.taps[.bottomRight] = [.longPress: .keepAwake(minutes: nil)] }
    fake.choices = choices
    var seen: [Feedback] = []
    d.onFeedback = { seen.append($0) }
    d.handle(.began(.bottomRight)); d.handle(.trigger(.bottomRight, .longPress))
    for distance in distances { d.handle(.holdMoved(.bottomRight, distance)) }
    return (fake, seen)
}

@Test func holdingWithoutDraggingKeepsTheFirstChoice() {
    let (fake, _) = hold(7, [0, 0.8, 2])
    #expect(fake.performed == [.keepAwake(minutes: nil)])
    #expect(fake.chosen.isEmpty)
}

@Test func draggingWalksTheChoicesBothWaysAndStopsAtTheLast() {
    #expect(hold(7, [9, 18, 9, 0]).0.chosen == [1, 2, 1, 0])
    #expect(hold(3, [200]).0.chosen == [2])
}

@Test func eachChoiceFeedsBackOnce() {
    let feedback = hold(7, [9, 9.5, 8.6, 18]).1
    #expect(feedback == [.action(.keepAwake(minutes: nil)), .choice(.keepAwake(minutes: nil), 1), .choice(.keepAwake(minutes: nil), 2)])
}

@Test func actionsWithoutChoicesIgnoreTheDrag() {
    #expect(hold(0, [40]).0.chosen.isEmpty)
}

// MARK: Fine control

/// Slides each stretch (millimeters, millimeters per second) at 100 frames a second and returns how much the level changed.
private func change(_ stretches: [(Double, Double)], pause: Double = 0, fine: Bool = true) -> Double {
    let (d, _) = make { $0.slides[.right] = .volume; $0.fineControl = fine }
    var level = 0.5, time = 10.0
    d.onFeedback = { if case .level(_, let value) = $0 { level = value } }
    d.handle(.began(.right), at: time)
    for (distance, speed) in stretches {
        let frames = max(1, Int((abs(distance) / speed * 100).rounded()))
        for _ in 0..<frames { time += 0.01; d.handle(.slide(.right, distance / Double(frames)), at: time) }
        time += pause
    }
    return level - 0.5
}

@Test func slidingSlowlyChangesTheLevelLess() {
    let slow = change([(17.5, 6)]), medium = change([(17.5, 25)]), fast = change([(17.5, 120)])
    #expect(abs(slow - 0.075) < 0.005)
    #expect(medium > slow * 1.5 && medium < 0.22)
    #expect(abs(fast - 0.25) < 0.001)
}

@Test func slowingDownAtTheEndFineTunes() {
    let total = change([(14, 100), (3.5, 5)])
    #expect(total > 0.2 && total < 0.225)
}

@Test func speedingUpAfterARestIsNotHeldBack() {
    #expect(change([(0.5, 5), (17.5, 120)], pause: 1) > 0.225)
}

@Test func tremblingInPlaceBarelyMovesTheLevel() {
    let tremble = (0..<20).map { ($0 % 2 == 0 ? 0.4 : -0.4, 40.0) }
    #expect(abs(change([(5, 6)] + tremble) - change([(5, 6)])) < 0.004)
}

@Test func fineControlCanBeTurnedOff() {
    #expect(abs(change([(17.5, 6)], fine: false) - 0.25) < 0.001)
}

@Test func fineControlOnlyAffectsLevels() {
    let (d, fake) = make { $0.slides[.bottom] = .seek }
    d.handle(.began(.bottom), at: 10)
    for frame in 1...20 { d.handle(.slide(.bottom, 1), at: 10 + Double(frame) * 0.2) }
    let (plain, expected) = make { $0.slides[.bottom] = .seek }
    plain.handle(.began(.bottom))
    for _ in 1...20 { plain.handle(.slide(.bottom, 1)) }
    #expect(!fake.steps.isEmpty && fake.steps == expected.steps)
}

@Test func olderFilesGetFineControl() throws {
    let config = try JSONDecoder().decode(Config.self, from: Data(#"{"sensitivity": 2}"#.utf8))
    #expect(config.fineControl && config.sensitivity == 2)
}

@Test func unevenReadingsOfANormalSlideCountFully() {
    // The trackpad reports 60 mm/s as a short step followed by a long one.
    let uneven = (0..<30).map { $0 % 2 == 0 ? (0.2, 20.0) : (1.0, 100.0) }
    #expect(change(uneven) > 18.0 / 70 * 0.97)
}
