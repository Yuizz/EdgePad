import Foundation

public struct Contact: Equatable, Sendable {
    public var id: Int
    public var position: Point
    /// Length of the contact ellipse in millimeters; palms are much longer than fingertips.
    public var majorAxis: Double
    public init(id: Int, position: Point, majorAxis: Double = 9) {
        self.id = id; self.position = position; self.majorAxis = majorAxis
    }
}

public struct TouchFrame: Sendable {
    public var time: TimeInterval
    public var surface: Surface
    public var contacts: [Contact]
    public init(time: TimeInterval, surface: Surface, contacts: [Contact]) {
        self.time = time; self.surface = surface; self.contacts = contacts
    }
}

public enum GestureEvent: Equatable, Sendable {
    /// A finger landed on a configured zone: the pointer should stay still.
    case began(Zone)
    /// Movement along the edge in millimeters; up and right are positive.
    case slide(Zone, Double)
    /// The slide was given up before the finger lifted. `ended` still follows.
    case slideAborted(Zone)
    case trigger(Zone, Gesture)
    /// Distance from where a long press started, in millimeters, while the finger is still down.
    case holdMoved(Zone, Double)
    /// The zone no longer owns the finger. `tapped` means the system may also produce a tap-to-click.
    case ended(Zone, tapped: Bool)
    /// A lone tap on a zone that only handles double taps: the click belongs to the system.
    case tapUnused(Zone)
}

public struct GestureRecognizer {
    public struct Tuning: Sendable {
        public var slideActivation = 3.0
        /// A diagonal start that got this far inward wants the pointer, not the edge.
        public var inwardMovement = 6.0
        public var tapMovement = 2.0
        public var tapDuration = 0.25
        public var doubleTapInterval = 0.3
        public var longPressDuration = 0.5
        /// Both taps of a double tap must land this close, in millimeters.
        public var doubleTapDistance = 10.0
        /// Largest contact that can start a gesture. Measured: fingers up to 10.7 mm, palms from 11.1.
        public var startMajorAxis = 11.0
        /// Largest contact during a whole tap or long press.
        public var tapMajorAxis = 11.0
        /// A finger that is already sliding may flatten up to this.
        public var slideMajorAxis = 20.0
        /// Taps are ignored for this long after a palm or several contacts.
        public var tapQuietTime = 0.5
        /// How close to the end of the trackpad the finger must rest to keep sliding.
        public var pushMargin = 10.0
        public var pushDelay = 0.15
        /// Millimeters per second.
        public var pushSpeed = 50.0
        public var staleAfter = 1.0

        public init(palmRejection: PalmRejection = .normal) {
            switch palmRejection {
            case .low: (startMajorAxis, tapMajorAxis, tapQuietTime) = (15, 12.5, 0.2)
            case .normal: break
            case .high: (startMajorAxis, tapMajorAxis, tapQuietTime) = (10, 10, 0.9)
            }
        }
    }

    public var layout: ZoneLayout
    public var bindings: [Zone: Set<Gesture>]
    public var tuning: Tuning
    /// Zones that keep sliding while the finger rests at the end of the trackpad.
    public var pushZones: Set<Zone> = []

    public init(layout: ZoneLayout = .init(), bindings: [Zone: Set<Gesture>], tuning: Tuning = .init()) {
        self.layout = layout; self.bindings = bindings; self.tuning = tuning
    }

    private struct Track {
        var id: Int
        var zone: Zone
        var start: Point
        var startTime: TimeInterval
        var travel = 0.0
        var canTap: Bool
    }

    private struct Slide {
        var id: Int
        var zone: Zone
        var last: Double
        /// 1 or -1, the way the finger is going; small wobbles do not change it.
        var heading: Double
        var turn: Double
        var length: Double
        var pushedAt: TimeInterval?
    }

    private enum State {
        case idle
        case tracking(Track)
        case sliding(Slide)
        /// The long press fired; dragging from here chooses a value.
        case pressing(Track)
        /// The gesture was abandoned; the pointer stays still until the finger lifts.
        case held(Zone)
        /// This touch is not ours; wait until every finger lifts.
        case blocked
    }

    private var state = State.idle
    private var pendingTap: (zone: Zone, time: TimeInterval, position: Point)?
    private var lastFrame: TimeInterval = 0
    private var lastCrowd = -TimeInterval.infinity

    public var isActive: Bool { activeZone != nil }

    /// Whether `tick` still has something to resolve.
    public var needsTick: Bool { isActive || pendingTap != nil }

    private var activeZone: Zone? {
        switch state {
        case .tracking(let t), .pressing(let t): t.zone
        case .sliding(let slide): slide.zone
        case .held(let zone): zone
        case .idle, .blocked: nil
        }
    }

    /// `acceptNew` is false while typing: nothing starts and whatever was going on is dropped.
    public mutating func process(_ frame: TouchFrame, acceptNew: Bool = true) -> [GestureEvent] {
        var out = tick(frame.time, acceptNew: acceptNew)
        lastFrame = frame.time

        guard let contact = frame.contacts.first else {
            out += lift(at: frame.time)
            return out
        }
        guard frame.contacts.count == 1, contact.majorAxis < sizeLimit else {
            lastCrowd = frame.time
            out += abandon()
            if !isActive { state = .blocked }
            return out
        }

        switch state {
        case .blocked, .held:
            break
        case .idle:
            guard acceptNew,
                  let zone = layout.zone(at: contact.position, in: frame.surface),
                  !bindings[zone, default: []].isEmpty
            else { state = .blocked; break }
            state = .tracking(Track(id: contact.id, zone: zone, start: contact.position, startTime: frame.time,
                                    canTap: frame.time - lastCrowd > tuning.tapQuietTime))
            out.append(.began(zone))
        case .tracking(var track):
            if contact.majorAxis > tuning.tapMajorAxis { track.canTap = false }
            out += track.id == contact.id ? advance(track, to: contact.position, in: frame.surface) : abandon()
        case .pressing(let track):
            guard track.id == contact.id else { out += abandon(); break }
            out.append(.holdMoved(track.zone, hypot(contact.position.x - track.start.x, contact.position.y - track.start.y)))
        case .sliding(var slide):
            guard slide.id == contact.id else { out += abandon(); break }
            let now = along(slide.zone, contact.position)
            if now != slide.last { out.append(.slide(slide.zone, now - slide.last)) }
            slide.last = now
            if abs(now - slide.turn) >= 1 {
                slide.heading = now > slide.turn ? 1 : -1
                slide.turn = now
            }
            state = .sliding(slide)
        }
        return out
    }

    /// Resolves everything that depends on time passing rather than on touches.
    public mutating func tick(_ now: TimeInterval, acceptNew: Bool = true) -> [GestureEvent] {
        guard acceptNew else { return interrupt() }
        var out: [GestureEvent] = []
        if isActive, now - lastFrame > tuning.staleAfter {
            out += cancel()
            state = .idle
        }
        if case .tracking(let t) = state, isBound(.longPress, t.zone), t.canTap,
           t.travel <= tuning.tapMovement, now - t.startTime >= tuning.longPressDuration {
            out.append(.trigger(t.zone, .longPress))
            state = .pressing(t)
        }
        out += push(now)
        if let pending = pendingTap, now - pending.time > tuning.doubleTapInterval {
            // A second tap already in progress on the same zone decides for itself.
            if case .tracking(let t) = state, t.zone == pending.zone { return out }
            out += flushPendingTap()
        }
        return out
    }

    /// Gives the finger back, for example after a physical click.
    public mutating func cancel() -> [GestureEvent] {
        guard let zone = activeZone else { return [] }
        let ended = GestureEvent.ended(zone, tapped: false)
        defer { state = .blocked }
        if case .sliding = state { return [.slideAborted(zone), ended] }
        return [ended]
    }

    /// Stops acting on this touch. After a slide or a long press the pointer stays still until the
    /// finger lifts; otherwise it would jump away while the finger is still on the edge.
    private mutating func abandon() -> [GestureEvent] {
        switch state {
        case .sliding(let slide):
            state = .held(slide.zone)
            return [.slideAborted(slide.zone)]
        case .pressing(let track):
            state = .held(track.zone)
            return []
        case .held:
            return []
        case .idle, .tracking, .blocked:
            return cancel()
        }
    }

    /// Typing started. A tap that nobody uses still belongs to the system as a click.
    private mutating func interrupt() -> [GestureEvent] {
        var out = abandon()
        if let zone = pendingTap?.zone, !isBound(.tap, zone) { out.append(.tapUnused(zone)) }
        pendingTap = nil
        return out
    }

    private var sizeLimit: Double {
        switch state {
        case .sliding, .pressing: tuning.slideMajorAxis
        default: tuning.startMajorAxis
        }
    }

    /// Keeps going when the finger ran out of trackpad.
    private mutating func push(_ now: TimeInterval) -> [GestureEvent] {
        guard case .sliding(var slide) = state, pushZones.contains(slide.zone) else { return [] }
        defer { state = .sliding(slide) }
        let room = slide.heading > 0 ? slide.length - slide.last : slide.last
        guard room < tuning.pushMargin else {
            slide.pushedAt = nil
            return []
        }
        guard let previous = slide.pushedAt else {
            slide.pushedAt = now + tuning.pushDelay
            return []
        }
        guard now > previous else { return [] }
        slide.pushedAt = now
        return [.slide(slide.zone, slide.heading * tuning.pushSpeed * (now - previous))]
    }

    private mutating func advance(_ track: Track, to p: Point, in surface: Surface) -> [GestureEvent] {
        var track = track
        let dx = p.x - track.start.x, dy = p.y - track.start.y
        let distance = (dx * dx + dy * dy).squareRoot()
        track.travel = max(track.travel, distance)
        state = .tracking(track)

        guard distance > tuning.tapMovement else { return [] }
        guard isBound(.slide, track.zone), !track.zone.isCorner else { return cancel() }
        let main = abs(track.zone.isVertical ? dy : dx), cross = abs(track.zone.isVertical ? dx : dy)
        // Clearly inward: release at once, or the pointer seems to lag.
        if cross > main * 2 { return cancel() }
        guard distance >= tuning.slideActivation else { return [] }
        // A diagonal start is undecided until one direction wins.
        guard main > cross else { return cross >= tuning.inwardMovement ? cancel() : [] }
        // Start counting here so the value does not jump by the activation distance.
        let now = along(track.zone, p)
        state = .sliding(Slide(
            id: track.id, zone: track.zone, last: now, heading: now > along(track.zone, track.start) ? 1 : -1, turn: now,
            length: track.zone.isVertical ? surface.height : surface.width
        ))
        return []
    }

    private mutating func lift(at now: TimeInterval) -> [GestureEvent] {
        defer { state = .idle }
        guard let zone = activeZone else { return [] }
        guard case .tracking(let track) = state, track.canTap,
              track.travel <= tuning.tapMovement, now - track.startTime <= tuning.tapDuration,
              isBound(.tap, zone) || isBound(.doubleTap, zone)
        else { return [.ended(zone, tapped: false)] }

        var out: [GestureEvent] = []
        if let pending = pendingTap, pending.zone == zone,
           hypot(pending.position.x - track.start.x, pending.position.y - track.start.y) <= tuning.doubleTapDistance {
            pendingTap = nil
            out.append(.trigger(zone, .doubleTap))
        } else {
            out += flushPendingTap()
            if isBound(.doubleTap, zone) {
                pendingTap = (zone, now, track.start)
            } else {
                out.append(.trigger(zone, .tap))
            }
        }
        return out + [.ended(zone, tapped: true)]
    }

    private mutating func flushPendingTap() -> [GestureEvent] {
        guard let zone = pendingTap?.zone else { return [] }
        pendingTap = nil
        return [isBound(.tap, zone) ? .trigger(zone, .tap) : .tapUnused(zone)]
    }

    private func isBound(_ gesture: Gesture, _ zone: Zone) -> Bool {
        bindings[zone, default: []].contains(gesture)
    }

    private func along(_ zone: Zone, _ p: Point) -> Double { zone.isVertical ? p.y : p.x }
}
