import Foundation

/// How much each app is used, to give each one a lasting place in the switcher with the likeliest ones
/// near the middle.
public struct AppUsage: Codable, Equatable, Sendable {
    private struct Record: Codable, Equatable { var score: Double; var last: Date }
    /// After this long, a visit counts half.
    private static let halfLife = 3 * 86_400.0
    /// Places only change after being away this long: moving an icon in the middle of the work makes the
    /// hand miss it.
    private static let pause = 4 * 3_600.0
    private var records: [String: Record] = [:]
    /// Apps from the middle outwards. Nil in files saved before places existed.
    private var places: [String]?

    public init() {}

    public mutating func visited(_ app: String, at now: Date) {
        settle(at: now)
        records[app] = Record(score: score(app, at: now) + 1, last: now)
        // Apps not used in about a month are forgotten.
        records = records.filter { score($0.key, at: now) > 0.001 }
        // A new app goes to an end, so it moves nobody.
        if places?.contains(app) == false { places?.append(app) }
    }

    /// After a pause, brings closer the apps that are used clearly more than the ones in better places.
    /// Each change trades two places and leaves the rest alone.
    public mutating func settle(at now: Date) {
        guard var places else {
            places = records.keys.sorted { (score($1, at: now), $0) < (score($0, at: now), $1) }
            return
        }
        guard let last = records.values.map(\.last).max(), now.timeIntervalSince(last) >= Self.pause else { return }
        let scores = Dictionary(uniqueKeysWithValues: places.map { ($0, score($0, at: now)) })
        for near in places.indices {
            let best = places.indices[near...].max { scores[places[$0]]! < scores[places[$1]]! }!
            if scores[places[best]]! > 2 * scores[places[near]]! { places.swapAt(near, best) }
        }
        self.places = places
    }

    /// Order to show `apps` in, left to right. It does not depend on which one is in front. Apps without a
    /// place go last, in the order they came in.
    public func arrangement(of apps: [String?]) -> [Int] {
        // The best place is the middle, and the next ones alternate: right, left, right...
        var positions: [String: Int] = [:]
        for (rank, app) in (places ?? []).enumerated() { positions[app] = rank.isMultiple(of: 2) ? -rank / 2 : (rank + 1) / 2 }
        func key(_ index: Int) -> (Int, Int) { (apps[index].flatMap { positions[$0] } ?? .max, index) }
        return apps.indices.sorted { key($0) < key($1) }
    }

    private func score(_ app: String, at now: Date) -> Double {
        guard let record = records[app] else { return 0 }
        return record.score * pow(0.5, max(0, now.timeIntervalSince(record.last)) / Self.halfLife)
    }
}
