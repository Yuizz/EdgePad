import Foundation

/// Sends values to a slow device from its own queue. While a write is running only the newest value
/// waits, so a fast slide never blocks the caller or piles up old values.
public final class LatestWriter: @unchecked Sendable {
    private let queue: DispatchQueue
    private let write: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var latest: Double?
    private var running = false

    public init(label: String, write: @escaping @Sendable (Double) -> Void) {
        queue = DispatchQueue(label: label, qos: .userInteractive)
        self.write = write
    }

    /// The last value sent, until the device has it.
    public var pending: Double? { lock.withLock { latest } }

    public func send(_ value: Double) {
        let start = lock.withLock {
            latest = value
            defer { running = true }
            return !running
        }
        if start { queue.async { self.drain() } }
    }

    private func drain() {
        while let value = lock.withLock({ latest }) {
            write(value)
            let done = lock.withLock {
                guard latest == value else { return false }
                latest = nil
                running = false
                return true
            }
            if done { return }
        }
    }

    /// Waits for the pending writes.
    public func finish() { queue.sync {} }
}
