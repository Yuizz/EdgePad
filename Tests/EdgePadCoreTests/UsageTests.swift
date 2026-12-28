import Foundation
import Testing
@testable import EdgePadCore

private let hour = 3_600.0
private let start = Date(timeIntervalSince1970: 1_800_000_000)

/// Visits in order, one second apart, starting `hours` after `start`.
private func visit(_ usage: inout AppUsage, _ visits: String, hours: Double = 0) {
    for (i, app) in visits.enumerated() { usage.visited(String(app), at: start + hours * hour + Double(i)) }
}

private func usage(_ visits: String) -> AppUsage {
    var usage = AppUsage()
    visit(&usage, visits)
    return usage
}

private func shelf(_ usage: AppUsage, open: String) -> String {
    let apps = open.map(String.init)
    return usage.arrangement(of: apps).map { apps[$0] }.joined()
}

@Test func switchingQuicklyKeepsEveryAppInItsPlace() {
    var u = usage("abcde")
    var seen: Set<String> = []
    for i in 0..<40 {
        visit(&u, String(Array("cdcbdadcda")[i % 10]), hours: Double(i) * 0.1)
        seen.insert(shelf(u, open: "abcde"))
    }
    #expect(seen == ["ecabd"], "\(seen.sorted())")
}

@Test func afterAPauseTheMostUsedAppsAreInTheMiddle() {
    var u = usage("abcde" + "ddddddddddddddd" + "eeeeeee" + "ccc")
    #expect(shelf(u, open: "abcde") == "ecabd")
    u.settle(at: start + 5 * hour)
    // From the middle outwards: d, e, c, and then a and b.
    #expect(Array(shelf(u, open: "abcde"))[1...3] == ["c", "d", "e"])
}

@Test(arguments: [(3.9, "cab"), (4.1, "acb")])
func placesOnlyChangeAfterAPause(hours: Double, expected: String) {
    var u = usage("abccccc")
    u.settle(at: start + hours * hour)
    #expect(shelf(u, open: "abc") == expected)
}

@Test func theFirstVisitAfterAPauseAlsoSettles() {
    var u = usage("abccccc")
    visit(&u, "b", hours: 5)
    #expect(shelf(u, open: "abc") == "acb")
}

@Test func aSmallDifferenceInUseMovesNothing() {
    var u = usage("abcbcbc")
    u.settle(at: start + 5 * hour)
    let before = shelf(u, open: "abc")
    visit(&u, "bba", hours: 6)
    u.settle(at: start + 12 * hour)
    #expect(shelf(u, open: "abc") == before)
}

@Test func openingAndClosingAppsKeepsTheOrderOfTheRest() {
    var u = usage("abcd")
    #expect(shelf(u, open: "abcd") == "cabd")
    #expect(shelf(u, open: "acd") == "cad")
    visit(&u, "x")
    #expect(shelf(u, open: "abcdx") == "xcabd")
}

@Test func oldUseCountsLessThanRecentUse() {
    var u = usage("aaaaaa")
    visit(&u, "bbb", hours: 30 * 24)
    u.settle(at: start + (30 * 24 + 5) * hour)
    #expect(shelf(u, open: "ab") == "ba")
}

@Test func appsNeverUsedKeepTheOrderTheyCameIn() {
    #expect(shelf(AppUsage(), open: "abcde") == "abcde")
    #expect(shelf(usage("c"), open: "abcde") == "cabde")
}

@Test func everyAppAppearsOnceEvenWithoutAnIdentifier() {
    #expect(usage("ab").arrangement(of: ["a", nil, "a", nil, "b"]) == [0, 2, 4, 1, 3])
    #expect(AppUsage().arrangement(of: ["a"]) == [0])
}

@Test func usageSurvivesSaving() throws {
    let u = usage("abcab")
    #expect(try JSONDecoder().decode(AppUsage.self, from: JSONEncoder().encode(u)) == u)
}

@Test func usageSavedBeforePlacesExistedIsKept() throws {
    let old = #"{"records":{"a":{"score":1,"last":1000},"b":{"score":5,"last":1000},"c":{"score":3,"last":1000}}}"#
    var u = try JSONDecoder().decode(AppUsage.self, from: Data(old.utf8))
    u.settle(at: Date(timeIntervalSinceReferenceDate: 1001))
    #expect(shelf(u, open: "abc") == "abc")
    #expect(shelf(u, open: "ab") == "ab")
    u.visited("d", at: Date(timeIntervalSinceReferenceDate: 1002))
    #expect(shelf(u, open: "abcd") == "abcd")
}
