import Foundation

/// Tells how much a movement counts from how fast the finger goes: slow ones less, normal ones fully.
struct FineControl {
    /// Millimeters per second.
    private let slow = 10.0, normal = 40.0
    private let slowest = 0.3
    /// Seconds the speed takes to follow the finger, so one noisy reading does not show.
    private let smoothing = 0.04

    /// Unknown until there are two readings.
    private var speed: Double?
    private var last: TimeInterval?

    mutating func factor(_ distance: Double, at time: TimeInterval) -> Double {
        defer { last = time }
        guard let last, time > last else { return factor }
        let elapsed = time - last, current = distance / elapsed
        // Signed, so a finger trembling in place averages to no speed at all.
        let previous = speed ?? current
        speed = previous + (current - previous) * (1 - exp(-elapsed / smoothing))
        return factor
    }

    private var factor: Double {
        guard let speed else { return 1 }
        let position = min(1, max(0, (abs(speed) - slow) / (normal - slow)))
        return slowest + (1 - slowest) * position
    }
}
