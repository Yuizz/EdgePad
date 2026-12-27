import AppKit
import os

let log = Logger(subsystem: "dev.jugo.edgepad", category: "gestures")

/// Keeps the pointer still during an edge gesture and hides the taps that belong to it.
final class PointerGuard {
    /// A real click while a finger is on an edge.
    var onPhysicalClick: () -> Void = {}
    var isGestureActive: () -> Bool = { false }

    private var tap: CFMachPort?
    private var moveTap: CFMachPort?
    private var worstDrift = 0.0
    private var disableClicks: DispatchWorkItem?
    private var frozenAt: CGPoint?
    private var swallowUntil: TimeInterval = 0
    private var swallowUp = false
    private var heldClick: [CGEvent] = []
    private static let replayMark: Int64 = 0x45444745

    var isRunning: Bool { tap != nil }

    /// Needs the Accessibility permission; returns false without it.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard AXIsProcessTrusted() else { return false }
        // Moves are dropped at the lowest level, before the window server uses them.
        moveTap = install(.cghidEventTap, [.mouseMoved, .leftMouseDragged])
        tap = install(.cgSessionEventTap, [.leftMouseDown, .leftMouseUp])
        return tap != nil
    }

    private func install(_ location: CGEventTapLocation, _ types: [CGEventType]) -> CFMachPort? {
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<PointerGuard>.fromOpaque(context).takeUnretainedValue()
            return owner.filter(type, event) ? Unmanaged.passUnretained(event) : nil
        }
        guard let port = CGEvent.tapCreate(
            tap: location, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: types.reduce(0) { $0 | 1 << $1.rawValue },
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return nil }
        // Off until a gesture starts: an active tap delays every pointer event of the whole system.
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        return port
    }

    func freeze() {
        guard frozenAt == nil else { return }
        Self.allowBackgroundControl
        frozenAt = CGEvent(source: nil)?.location
        worstDrift = 0
        disableClicks?.cancel()
        for port in [tap, moveTap] { if let port { CGEvent.tapEnable(tap: port, enable: true) } }
        CGAssociateMouseAndMouseCursorPosition(0)
    }

    /// Pins the pointer. Called for every touch frame during a gesture, whatever position the
    /// system reports, because dropped events can leave that position outdated.
    func hold() {
        guard let frozenAt else { return }
        if let now = CGEvent(source: nil)?.location {
            worstDrift = max(worstDrift, hypot(now.x - frozenAt.x, now.y - frozenAt.y))
        }
        CGWarpMouseCursorPosition(frozenAt)
    }

    func release() {
        guard frozenAt != nil else { return }
        hold()
        frozenAt = nil
        if let moveTap { CGEvent.tapEnable(tap: moveTap, enable: false) }
        disableClicksSoon()
        // Also ends the short pause in pointer movement that follows a warp.
        CGAssociateMouseAndMouseCursorPosition(1)
        log.notice("pointer released, worst drift \(self.worstDrift, privacy: .public) pt, taps \(self.moveTap != nil, privacy: .public)/\(self.tap != nil, privacy: .public)")
    }

    /// Clicks stay filtered a little longer, because tap-to-click arrives after the finger lifts.
    private func disableClicksSoon() {
        let work = DispatchWorkItem { [weak self] in
            guard let self, let tap, frozenAt == nil else { return }
            if swallowUp { disableClicksSoon() } else { CGEvent.tapEnable(tap: tap, enable: false) }
        }
        disableClicks = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// The window server ignores pointer requests from background apps without this private property.
    private static let allowBackgroundControl: Void = {
        guard let connection = privateSymbol("SkyLight", "CGSMainConnectionID", as: (@convention(c) () -> Int32).self),
              let set = privateSymbol("SkyLight", "CGSSetConnectionProperty", as: (@convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32).self)
        else { return }
        let id = connection()
        _ = set(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()

    /// Tap-to-click arrives shortly after the finger lifts.
    func expectTapClick() {
        heldClick = []
        swallowUntil = ProcessInfo.processInfo.systemUptime + 0.25
    }

    /// The tap turned out not to be ours: give the click back.
    func replayClick() {
        for event in heldClick {
            event.setIntegerValueField(.eventSourceUserData, value: Self.replayMark)
            event.post(tap: .cgSessionEventTap)
        }
        heldClick = []
    }

    func discardClick() { heldClick = [] }

    /// Returns whether the event continues to the apps.
    private func filter(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout:
            guard frozenAt != nil else { break }
            for port in [tap, moveTap] { if let port { CGEvent.tapEnable(tap: port, enable: true) } }
        case .mouseMoved, .leftMouseDragged:
            return frozenAt == nil
        case .leftMouseDown:
            if event.getIntegerValueField(.eventSourceUserData) == Self.replayMark { return true }
            if ProcessInfo.processInfo.systemUptime < swallowUntil {
                swallowUp = true
                heldClick = [event.copy()].compactMap { $0 }
                return false
            }
            if isGestureActive() { onPhysicalClick() }
        case .leftMouseUp:
            guard swallowUp, event.getIntegerValueField(.eventSourceUserData) != Self.replayMark else { return true }
            swallowUp = false
            if !heldClick.isEmpty, let copy = event.copy() { heldClick.append(copy) }
            return false
        default: break
        }
        return true
    }
}
