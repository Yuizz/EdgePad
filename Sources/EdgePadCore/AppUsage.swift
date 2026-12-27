import Foundation

/// How much each app is used, to keep the likeliest ones close in the switcher.
public struct AppUsage: Codable, Equatable, Sendable {
    private struct Record: Codable, Equatable { var score: Double; var last: Date }
    /// After this long, a visit counts half.
    private static let halfLife = 3 * 86_400.0
    private var records: [String: Record] = [:]

    public init() {}
    public mutating func visited(_ app: String, at now: Date) {
        records[app] = Record(score: score(app, at: now) + 1, last: now)
        // Apps not used in about a month are forgotten.
        records = records.filter { score($0.key, at: now) > 0.001 }
    }

    /// Order to show `apps` in: the front one in the middle, the one used before it on its right, and the
    /// rest outwards from the most to the least used, alternating sides. Ties keep the order of `apps`.
    public func arrangement(of apps: [String?], front: Int) -> [Int] {
        let now = records.values.map(\.last).max() ?? .distantPast
        let previous = apps.indices
            .filter { $0 != front && last(apps[$0]) != nil }
            .max { last(apps[$0])! < last(apps[$1])! }
        let others = apps.indices
            .filter { $0 != front && $0 != previous }
            .map { (index: $0, score: apps[$0].map { score($0, at: now) } ?? 0) }
            .sorted { ($1.score, $0.index) < ($0.score, $1.index) }
            .map(\.index)
        var order = [front]
        for (i, app) in ((previous.map { [$0] } ?? []) + others).enumerated() {
            if i.isMultiple(of: 2) { order.append(app) } else { order.insert(app, at: 0) }
        }
        return order
    }

    private func last(_ app: String?) -> Date? { app.flatMap { records[$0]?.last } }

    private func score(_ app: String, at now: Date) -> Double {
        guard let record = records[app] else { return 0 }
        return record.score * pow(0.5, max(0, now.timeIntervalSince(record.last)) / Self.halfLife)
    }
}
