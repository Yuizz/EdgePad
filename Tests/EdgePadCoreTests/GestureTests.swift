import Testing
@testable import EdgePadCore

private let pad = Surface(width: 122, height: 74)
private let all = Set(Gesture.allCases)

/// Drives a recognizer with one-finger strokes and collects what it emits.
private struct Pad {
    var r: GestureRecognizer
    var time = 10.0
    var events: [GestureEvent] = []

    init(_ bindings: [Zone: Set<Gesture>]) { r = GestureRecognizer(bindings: bindings) }

    mutating func frame(_ contacts: [Contact], accept: Bool = true) {
        events += r.process(TouchFrame(time: time, surface: pad, contacts: contacts), acceptNew: accept)
        time += 0.01
    }
    mutating func touch(_ x: Double, _ y: Double, size: Double = 9, accept: Bool = true) {
        frame([Contact(id: 1, position: Point(x, y), majorAxis: size)], accept: accept)
    }
    mutating func hold(_ x: Double, _ y: Double, _ seconds: Double) {
        let end = time + seconds
        while time < end { touch(x, y) }
    }
    mutating func drag(_ a: Point, _ b: Point, steps: Int = 20) {
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            touch(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
        }
    }
    mutating func lift() { frame([]) }
    mutating func tap(_ x: Double, _ y: Double) { hold(x, y, 0.05); lift() }
    mutating func wait(_ seconds: Double) { time += seconds; events += r.tick(time) }

    var triggers: [GestureEvent] { events.filter { if case .trigger = $0 { true } else { false } } }
    var slid: Double { events.reduce(0) { if case .slide(_, let d) = $1 { $0 + d } else { $0 } } }
}

@Test(arguments: [
    (2.0, 37.0, Zone.left), (120, 37, .right), (61, 72, .top), (61, 2, .bottom),
    (2, 72, .topLeft), (120, 72, .topRight), (2, 2, .bottomLeft), (120, 2, .bottomRight),
    (12, 12, .bottomLeft), (7, 37, .left),
] as [(Double, Double, Zone)])
func zoneUnderFinger(x: Double, y: Double, expected: Zone) {
    #expect(ZoneLayout(band: 7, corner: 13).zone(at: Point(x, y), in: pad) == expected)
}

@Test(arguments: [(61.0, 37.0), (7.5, 37.0), (61.0, 66.5), (14.0, 14.0)])
func centerHasNoZone(x: Double, y: Double) {
    #expect(ZoneLayout(band: 7, corner: 13).zone(at: Point(x, y), in: pad) == nil)
}

@Test(arguments: [
    (Zone.right, Point(120, 20), Point(120, 50), 27.0), (.right, Point(120, 50), Point(120, 20), -27),
    (.left, Point(2, 20), Point(2, 50), 27), (.top, Point(30, 72), Point(60, 72), 27),
    (.bottom, Point(60, 2), Point(30, 2), -27),
])
func slideIsProportionalAndSigned(zone: Zone, from: Point, to: Point, expected: Double) {
    var p = Pad([zone: [.slide]])
    p.drag(from, to); p.lift()
    #expect(p.events.first == .began(zone))
    #expect(p.events.last == .ended(zone, tapped: false))
    #expect(abs(p.slid - expected) < 1.6)
    #expect(p.triggers.isEmpty)
}

@Test func slideKeepsGoingWhenTheFingerDriftsInward() {
    var p = Pad([.right: [.slide]])
    p.drag(Point(120, 20), Point(120, 35)); p.drag(Point(120, 35), Point(108, 55)); p.lift()
    #expect(p.slid > 30)
}

@Test func strokesFromTheCenterNeverTrigger() {
    var p = Pad([.right: all])
    p.drag(Point(60, 37), Point(121, 37)); p.drag(Point(121, 37), Point(121, 60)); p.lift()
    #expect(p.events.isEmpty)
}

@Test func movingInwardGivesThePointerBack() {
    var p = Pad([.left: all])
    p.drag(Point(2, 37), Point(40, 40))
    #expect(p.events == [.began(.left), .ended(.left, tapped: false)])
}

@Test func unconfiguredZonesDoNothing() {
    var p = Pad([.left: all, .right: []])
    p.drag(Point(120, 20), Point(120, 50)); p.lift(); p.tap(61, 2); p.wait(1)
    #expect(p.events.isEmpty)
}

@Test func secondFingerCancelsUntilEverythingLifts() {
    var p = Pad([.right: all])
    p.drag(Point(120, 20), Point(120, 40))
    p.events = []
    p.frame([Contact(id: 1, position: Point(120, 40)), Contact(id: 2, position: Point(60, 40))])
    p.drag(Point(120, 40), Point(120, 60)); p.lift()
    #expect(p.events == [.slideAborted(.right), .ended(.right, tapped: false)])
}

@Test func palmCancels() {
    var p = Pad([.right: all])
    p.touch(120, 20); p.touch(120, 20, size: 30); p.drag(Point(120, 20), Point(120, 50)); p.lift()
    #expect(p.events == [.began(.right), .ended(.right, tapped: false)])
}

@Test func touchesThatStartWhileTypingAreIgnored() {
    var p = Pad([.right: all])
    p.touch(120, 20, accept: false); p.drag(Point(120, 20), Point(120, 50)); p.lift()
    #expect(p.events.isEmpty)
}

@Test func tapFiresOnceImmediatelyWithoutDoubleTap() {
    var p = Pad([.topLeft: [.tap]])
    p.tap(2, 72)
    #expect(p.triggers == [.trigger(.topLeft, .tap)])
    #expect(p.events.last == .ended(.topLeft, tapped: true))
    p.wait(1)
    #expect(p.triggers.count == 1)
}

@Test func tapWaitsForAPossibleDoubleTap() {
    var p = Pad([.right: all])
    p.tap(120, 37)
    #expect(p.triggers.isEmpty)
    p.wait(0.35)
    #expect(p.triggers == [.trigger(.right, .tap)])
}

@Test func doubleTapReplacesTap() {
    var p = Pad([.right: all])
    p.tap(120, 37); p.time += 0.1; p.tap(120, 37); p.wait(1)
    #expect(p.triggers == [.trigger(.right, .doubleTap)])
}

@Test func tapsOnDifferentZonesAreNotADoubleTap() {
    var p = Pad([.right: all, .left: all])
    p.tap(120, 37); p.time += 0.1; p.tap(2, 37); p.wait(1)
    #expect(p.triggers == [.trigger(.right, .tap), .trigger(.left, .tap)])
}

@Test func loneTapOnDoubleTapOnlyZoneIsReturned() {
    var p = Pad([.right: [.doubleTap]])
    p.tap(120, 37); p.wait(1)
    #expect(p.triggers.isEmpty)
    #expect(p.events.last == .tapUnused(.right))
}

@Test func longPressFiresOnceAndIsNotATap() {
    var p = Pad([.topRight: all])
    p.hold(120, 72, 1.2); p.lift(); p.wait(1)
    #expect(p.triggers == [.trigger(.topRight, .longPress)])
}

@Test func slowTouchWithoutLongPressDoesNothing() {
    var p = Pad([.right: [.tap, .slide]])
    p.hold(120, 37, 0.6); p.lift(); p.wait(1)
    #expect(p.triggers.isEmpty)
}

@Test func physicalClickCancels() {
    var p = Pad([.right: all])
    p.touch(120, 37)
    #expect(p.r.cancel() == [.ended(.right, tapped: false)])
    p.lift(); p.wait(1)
    #expect(p.triggers.isEmpty)
}

@Test func lostTouchesReleaseThePointer() {
    var p = Pad([.right: all])
    p.drag(Point(120, 20), Point(120, 40)); p.events = []
    p.wait(2)
    #expect(p.events == [.slideAborted(.right), .ended(.right, tapped: false)])
}

@Test func secondTapOnlyNeedsToStartInTime() {
    var p = Pad([.right: all])
    p.tap(120, 37); p.time += 0.25; p.hold(120, 37, 0.15); p.lift(); p.wait(1)
    #expect(p.triggers == [.trigger(.right, .doubleTap)])
}

// MARK: Palm rejection

@Test func typingCancelsATouchAlreadyInProgress() {
    var p = Pad([.right: all])
    p.drag(Point(120, 20), Point(120, 40)); p.events = []
    p.touch(120, 40, accept: false); p.drag(Point(120, 40), Point(120, 60)); p.lift()
    #expect(p.events == [.slideAborted(.right), .ended(.right, tapped: false)])
}

@Test func typingDropsAPendingTap() {
    var p = Pad([.right: all])
    p.tap(120, 37); p.frame([], accept: false); p.wait(1)
    #expect(p.triggers.isEmpty)
}

@Test func typingRightAfterAClickStillDeliversTheClick() {
    var p = Pad([.right: [.doubleTap]])
    p.tap(120, 37); p.frame([], accept: false); p.wait(1)
    #expect(p.events.last == .tapUnused(.right))
}

@Test func flatContactsAreNotTaps() {
    var p = Pad([.right: all])
    for _ in 0..<2 { p.touch(120, 37); p.touch(120, 37, size: 13.5); p.lift(); p.time += 0.1 }
    p.wait(1)
    #expect(p.triggers.isEmpty)
}

@Test func tapsRightAfterSeveralContactsAreIgnored() {
    var p = Pad([.right: all])
    p.frame([Contact(id: 1, position: Point(120, 40)), Contact(id: 2, position: Point(100, 30))]); p.lift()
    p.time += 0.1; p.tap(120, 37); p.time += 0.1; p.tap(120, 37); p.wait(1)
    #expect(p.triggers.isEmpty)
    p.tap(120, 37); p.time += 0.1; p.tap(120, 37)
    #expect(p.triggers == [.trigger(.right, .doubleTap)])
}

@Test func slidesRightAfterScrollingStillWork() {
    var p = Pad([.right: all])
    p.frame([Contact(id: 1, position: Point(60, 40)), Contact(id: 2, position: Point(70, 40))]); p.lift()
    p.drag(Point(120, 20), Point(120, 50))
    #expect(p.slid > 20)
}

@Test func doubleTapNeedsBothTapsInTheSamePlace() {
    var p = Pad([.right: all])
    p.tap(120, 20); p.time += 0.1; p.tap(120, 50); p.wait(1)
    #expect(p.triggers == [.trigger(.right, .tap), .trigger(.right, .tap)])
}

@Test func aSlidingFingerMayFlatten() {
    var p = Pad([.right: all])
    p.drag(Point(120, 20), Point(120, 40)); p.touch(120, 42, size: 17); p.touch(120, 50, size: 17)
    #expect(p.slid > 25)
}

/// Sizes measured on a real trackpad: sliding finger 7-9.5 mm, pressed finger up to 10.7, palm from 11.1.
@Test(arguments: [
    (PalmRejection.low, 11.3, true), (.normal, 11.3, false), (.normal, 10.7, true), (.high, 10.7, false), (.high, 9.5, true),
])
func rejectionLevelDecidesHowFlatAFingerCanStart(level: PalmRejection, size: Double, slides: Bool) {
    var p = Pad([.right: all])
    p.r.tuning = .init(palmRejection: level)
    p.touch(120, 20, size: size); p.touch(120, 30, size: size); p.touch(120, 40, size: size)
    #expect((p.slid > 0) == slides)
}

// MARK: The pointer stays put until the finger lifts

@Test func aCancelledSlideKeepsThePointerUntilLift() {
    var p = Pad([.right: all])
    p.drag(Point(120, 20), Point(120, 40)); p.events = []
    p.frame([Contact(id: 1, position: Point(120, 40)), Contact(id: 2, position: Point(90, 40))])
    p.drag(Point(120, 40), Point(100, 60))
    #expect(p.events == [.slideAborted(.right)])
    p.lift()
    #expect(p.events == [.slideAborted(.right), .ended(.right, tapped: false)])
}

@Test func typingDuringASlideKeepsThePointerUntilLift() {
    var p = Pad([.right: all])
    p.drag(Point(120, 20), Point(120, 40)); p.events = []
    p.touch(120, 41, accept: false); p.drag(Point(120, 41), Point(120, 60))
    #expect(p.events == [.slideAborted(.right)])
}

@Test func aSlideMayStartDiagonally() {
    var p = Pad([.right: all])
    p.drag(Point(120, 20), Point(116.5, 23), steps: 6); p.drag(Point(116.5, 23), Point(117, 50)); p.lift()
    #expect(p.slid > 20)
}

@Test(arguments: [(Zone.left, Point(2, 37), Point(4.5, 37.5)), (.bottom, Point(60, 2), Point(60.5, 4.5)), (.bottomLeft, Point(2, 2), Point(4, 4))])
func movingInwardReleasesThePointerRightAway(zone: Zone, from: Point, to: Point) {
    var p = Pad([zone: all])
    p.drag(from, to, steps: 3)
    #expect(p.events == [.began(zone), .ended(zone, tapped: false)])
}

@Test func aClickDuringASlideAbortsIt() {
    var p = Pad([.right: all])
    p.drag(Point(120, 20), Point(120, 40))
    #expect(p.r.cancel() == [.slideAborted(.right), .ended(.right, tapped: false)])
}

// MARK: Reaching the end of the trackpad

private func pushing(from: Point, to: Point, zones: Set<Zone> = [.bottom]) -> Pad {
    var p = Pad([.bottom: all])
    p.r.pushZones = zones
    p.drag(from, to)
    p.events = []
    p.hold(to.x, to.y, 1)
    return p
}

@Test func restingAtTheEndKeepsSliding() {
    #expect(pushing(from: Point(80, 2), to: Point(118, 2)).slid > 30)
    #expect(pushing(from: Point(40, 2), to: Point(4, 2)).slid < -30)
}

@Test func restingElsewhereOrInOtherZonesDoesNotSlide() {
    #expect(pushing(from: Point(40, 2), to: Point(80, 2)).slid == 0)
    #expect(pushing(from: Point(80, 2), to: Point(118, 2), zones: []).slid == 0)
}

@Test func leavingTheEndDoesNotPushBackToIt() {
    // Starts next to the right end but moves left: the finger wants to go left.
    #expect(pushing(from: Point(120, 2), to: Point(113.5, 2)).slid == 0)
}

// MARK: Hold, then drag

private func holdDistances(_ p: Pad) -> [Double] {
    p.events.compactMap { if case .holdMoved(_, let d) = $0 { d } else { nil } }
}

@Test(arguments: [Point(90, 2), Point(120, 32), Point(99, 23)])
func draggingAfterALongPressReportsTheDistanceInAnyDirection(to: Point) {
    var p = Pad([.bottomRight: [.longPress]])
    p.hold(120, 2, 0.6); p.drag(Point(120, 2), to)
    #expect(p.triggers == [.trigger(.bottomRight, .longPress)])
    #expect(abs((holdDistances(p).last ?? 0) - 30) < 0.5)
    #expect(!p.events.contains(.ended(.bottomRight, tapped: false)))
    p.drag(to, Point(120, 2)); p.lift()
    #expect((holdDistances(p).last ?? 99) < 0.5)
    #expect(p.events.last == .ended(.bottomRight, tapped: false))
}

@Test func aSecondFingerStopsTheDragButKeepsThePointer() {
    var p = Pad([.bottomRight: [.longPress]])
    p.hold(120, 2, 0.6); p.events = []
    p.frame([Contact(id: 1, position: Point(120, 2)), Contact(id: 2, position: Point(60, 40))])
    p.drag(Point(120, 2), Point(90, 2))
    #expect(p.events.isEmpty)
}
