import Foundation
import Testing
@testable import EdgePadCore

private let day = 86_400.0
private let start = Date(timeIntervalSince1970: 1_800_000_000)

/// Visits in order, one minute apart unless `every` says otherwise.
private func usage(_ visits: String, every seconds: Double = 60) -> AppUsage {
    var usage = AppUsage()
    for (i, app) in visits.enumerated() { usage.visited(String(app), at: start + Double(i) * seconds) }
    return usage
}

private func shelf(_ usage: AppUsage, open: String, front: Character) -> String {
    let apps = open.map(String.init)
    return usage.arrangement(of: apps, front: apps.firstIndex(of: String(front))!).map { apps[$0] }.joined()
}

@Test func theMostUsedAppsSurroundTheCurrentOne() {
    // By use: d, c, b, a, and e never. Reading outwards from d: c, b, a, e.
    #expect(shelf(usage("abcdbcdcdcd"), open: "abcde", front: "d") == "ebdca")
}

@Test(arguments: [("ab", "b", "ba"), ("abc", "c", "acb"), ("abcd", "d", "bdca")])
func thePreviousAppIsOneStepToTheRight(visits: String, front: Character, expected: String) {
    #expect(shelf(usage(visits), open: String(visits), front: front) == expected)
}

@Test func thePreviousAppGoesFirstEvenIfItIsRarelyUsed() {
    #expect(shelf(usage("abababacb"), open: "abc", front: "b") == "abc")
}

@Test func appsNeverUsedKeepTheOrderTheyCameIn() {
    #expect(shelf(AppUsage(), open: "abcde", front: "a") == "ecabd")
}

@Test func oldUseCountsLessThanRecentUse() {
    var u = usage("aaaaaa")
    for i in 0..<3 { u.visited("b", at: start + 30 * day + Double(i)) }
    u.visited("p", at: start + 30 * day + 10)
    u.visited("f", at: start + 30 * day + 20)
    #expect(shelf(u, open: "abpf", front: "f") == "bfpa")
}

@Test func everyAppAppearsOnceEvenWithoutAnIdentifier() {
    let order = usage("ab").arrangement(of: ["a", nil, "a", nil, "b"], front: 1)
    #expect(order.sorted() == [0, 1, 2, 3, 4])
    #expect(AppUsage().arrangement(of: ["a"], front: 0) == [0])
}

@Test func usageSurvivesSaving() throws {
    let u = usage("abcab")
    #expect(try JSONDecoder().decode(AppUsage.self, from: JSONEncoder().encode(u)) == u)
}
