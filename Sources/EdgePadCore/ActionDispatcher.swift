import Foundation

public protocol LevelControlling: AnyObject {
    /// nil when the current hardware has no such control.
    func level(_ kind: LevelKind) -> Double?
    func setLevel(_ kind: LevelKind, _ value: Double)
}

public protocol ActionPerforming: AnyObject {
    func perform(_ action: TapAction)
    /// `direction` is 1 for up/right and -1 for down/left.
    func step(_ action: SlideAction, direction: Int)

    /// Values to choose from by dragging right after a long press ran `action`; 0 when it has none.
    func choiceCount(for action: TapAction) -> Int
    func choose(_ index: Int, for action: TapAction)

    /// Shows the list of a picker action; nil when there is nothing to pick.
    func beginPicking(_ action: SlideAction) -> PickerStart?
    func pick(_ action: SlideAction, selected: Int)
    /// Hides the list. Runs the last selected item only when `commit` is true.
    func endPicking(_ action: SlideAction, commit: Bool)
}

public struct PickerStart: Equatable, Sendable {
    public var count: Int
    public var index: Int
    public init(count: Int, index: Int) { self.count = count; self.index = index }
}

public enum Feedback: Equatable, Sendable {
    case level(LevelKind, Double)
    case unavailable(LevelKind)
    case step(SlideAction, Int)
    case action(TapAction)
    case choice(TapAction, Int)
}

/// Turns recognized gestures into actions according to the configuration.
public final class ActionDispatcher {
    public var config: Config
    public var onFeedback: (Feedback) -> Void = { _ in }
    private let levels: LevelControlling
    private let performer: ActionPerforming

    public init(config: Config, levels: LevelControlling, performer: ActionPerforming) {
        self.config = config; self.levels = levels; self.performer = performer
    }

    /// Finger travel that covers the whole 0...1 range at sensitivity 1.
    private let fullRange = 70.0
    private var target: Double?
    private var travel = 0.0
    private var fineControl = FineControl()
    private var reportedUnavailable = false
    private var picker = Picker.closed
    private var holding: (action: TapAction, count: Int, chosen: Int)?
    /// Finger travel per choice, in millimeters.
    private let choiceLength = 9.0

    private enum Picker {
        case closed
        case open(SlideAction, count: Int, position: Double, selected: Int)
        /// Nothing to pick, or already finished: ignore the rest of this gesture.
        case done
    }

    /// `time` is when the finger was read; without it every slide counts as a normal one.
    public func handle(_ event: GestureEvent, at time: TimeInterval? = nil) {
        switch event {
        case .began:
            target = nil
            travel = 0
            fineControl = FineControl()
            reportedUnavailable = false
            picker = .closed
            holding = nil
        case .slide(let zone, let distance):
            let action = config.slides[zone, default: .none]
            var factor = config.sensitivity
            if config.fineControl, action.level != nil, let time { factor *= fineControl.factor(distance, at: time) }
            slide(action, distance * factor)
        case .trigger(let zone, let gesture):
            let action = config.taps[zone]?[gesture] ?? .none
            guard action != .none else { return }
            performer.perform(action)
            onFeedback(.action(action))
            let count = gesture == .longPress ? performer.choiceCount(for: action) : 0
            holding = count > 0 ? (action, count, 0) : nil
        case .ended: endPicking(commit: true)
        case .slideAborted: endPicking(commit: false)
        case .holdMoved(_, let distance): choose(at: distance)
        case .tapUnused: break
        }
    }

    private func slide(_ action: SlideAction, _ distance: Double) {
        if let kind = action.level {
            // Accumulate on our own value: hardware rounds, and small movements would be lost.
            guard let current = target ?? levels.level(kind) else {
                if !reportedUnavailable { onFeedback(.unavailable(kind)) }
                reportedUnavailable = true
                return
            }
            let value = min(1, max(0, current + distance / fullRange))
            target = value
            levels.setLevel(kind, value)
            onFeedback(.level(kind, value))
        } else if action.isPicker {
            pick(action, distance)
        } else if action != .none {
            travel += distance
            while abs(travel) >= action.stepLength {
                let direction = travel > 0 ? 1 : -1
                travel -= Double(direction) * action.stepLength
                performer.step(action, direction: direction)
                onFeedback(.step(action, direction))
            }
        }
    }

    private func pick(_ action: SlideAction, _ distance: Double) {
        if case .closed = picker {
            if let start = performer.beginPicking(action), start.count > 0 {
                picker = .open(action, count: start.count, position: Double(start.index), selected: start.index)
            } else {
                picker = .done
            }
        }
        guard case .open(_, let count, var position, var selected) = picker else { return }
        // Long lists use shorter steps, so one stroke along the edge reaches everything.
        let itemLength = min(12, 90 / Double(max(1, count - 1)))
        position = min(Double(count - 1), max(0, position + distance / itemLength))
        // Past the midpoint, not at it, so a shaky finger does not flicker between two items.
        if abs(position - Double(selected)) > 0.6 {
            let next = Int(position.rounded())
            onFeedback(.step(action, next > selected ? 1 : -1))
            selected = next
        }
        picker = .open(action, count: count, position: position, selected: selected)
        performer.pick(action, selected: selected)
    }

    private func choose(at distance: Double) {
        guard let (action, count, chosen) = holding else { return }
        let position = min(Double(count - 1), distance / choiceLength)
        guard abs(position - Double(chosen)) > 0.6 else { return }
        let index = Int(position.rounded())
        holding?.chosen = index
        performer.choose(index, for: action)
        onFeedback(.choice(action, index))
    }

    private func endPicking(commit: Bool) {
        if case .open(let action, _, _, _) = picker { performer.endPicking(action, commit: commit) }
        picker = .done
    }
}
