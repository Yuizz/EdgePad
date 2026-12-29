import Foundation

/// Release number such as 0.1.2, with or without a leading "v". Missing parts count as zero.
public struct Version: Comparable, CustomStringConvertible, Sendable {
    private let parts: [Int]

    public init?(_ text: String) {
        let numbers = text.drop { $0 == "v" }.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !numbers.isEmpty, numbers.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        var parts = numbers.compactMap { $0 }
        while parts.count < 3 { parts.append(0) }
        self.parts = parts
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }
    public static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

public enum Updates {
    /// Version in GitHub's answer about the latest release, if it is newer than the current one.
    public static func newer(than current: Version, in answer: Data) -> Version? {
        struct Release: Decodable { let tag_name: String }
        guard let release = try? JSONDecoder().decode(Release.self, from: answer), let version = Version(release.tag_name) else { return nil }
        return version > current ? version : nil
    }

    /// Once a day after an answer; without one, the next attempt is due right away.
    public static func isDue(lastAnswer: Date?, now: Date) -> Bool {
        guard let lastAnswer else { return true }
        // A clock moved back must not silence the check.
        return abs(now.timeIntervalSince(lastAnswer)) >= 24 * 3_600
    }
}
