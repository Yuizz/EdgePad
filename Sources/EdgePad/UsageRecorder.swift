import EdgePadCore
import Foundation

/// Keeps `AppUsage` on disk, next to the configuration. It never leaves this Mac.
final class UsageRecorder {
    private var usage: AppUsage
    private let url: URL
    private let queue = DispatchQueue(label: "EdgePad.usage", qos: .utility)

    init(url: URL) {
        self.url = url
        usage = (try? JSONDecoder().decode(AppUsage.self, from: Data(contentsOf: url))) ?? AppUsage()
    }

    /// For the switcher, which may be the first thing used after a pause.
    func settled() -> AppUsage {
        usage.settle(at: Date())
        return usage
    }

    func visited(_ app: String) {
        usage.visited(app, at: Date())
        let usage = usage, url = url
        queue.async {
            do { try JSONEncoder().encode(usage).write(to: url, options: .atomic) } catch { NSLog("EdgePad: could not save the app usage: \(error)") }
        }
    }
}
