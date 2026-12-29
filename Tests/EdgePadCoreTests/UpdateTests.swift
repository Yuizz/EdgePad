import Foundation
import Testing
@testable import EdgePadCore

private func answer(_ tag: String) -> Data { Data(#"{"tag_name":"\#(tag)","html_url":"https://example.com"}"#.utf8) }

@Test(arguments: [
    ("0.1.2", "v0.1.3", "0.1.3"), ("0.1.9", "v0.1.10", "0.1.10"), ("0.9.9", "v1.0", "1.0.0"), ("0.1.2", "0.2.0", "0.2.0"),
])
func aNewerReleaseIsOffered(current: String, tag: String, offered: String) throws {
    #expect(Updates.newer(than: try #require(Version(current)), in: answer(tag))?.description == offered)
}

@Test(arguments: [("0.1.2", "v0.1.2"), ("0.1.10", "v0.1.9"), ("1.0.0", "v1.0"), ("1.0", "v0.9.9")])
func theSameOrAnOlderReleaseIsNotOffered(current: String, tag: String) throws {
    #expect(Updates.newer(than: try #require(Version(current)), in: answer(tag)) == nil)
}

@Test(arguments: [#"{"message":"Not Found"}"#, "<html>", "", #"{"tag_name":"nightly"}"#, #"{"tag_name":"v1.-2.0"}"#, #"{"tag_name":""}"#])
func anUnexpectedAnswerOffersNothing(_ text: String) throws {
    #expect(Updates.newer(than: try #require(Version("0.1.2")), in: Data(text.utf8)) == nil)
}

@Test func theCheckRunsOnceADay() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(Updates.isDue(lastAnswer: nil, now: now))
    #expect(!Updates.isDue(lastAnswer: now - 23 * 3_600, now: now))
    #expect(Updates.isDue(lastAnswer: now - 24 * 3_600, now: now))
    #expect(Updates.isDue(lastAnswer: now + 48 * 3_600, now: now))
}

@Test func updateChecksAreOnForOlderFilesAndCanBeTurnedOff() throws {
    #expect(try JSONDecoder().decode(Config.self, from: Data("{}".utf8)).checksForUpdates)
    var config = Config()
    config.checksForUpdates = false
    #expect(try !JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config)).checksForUpdates)
}
