import Foundation
import Testing
@testable import Tuner

/// A record that's gone or empty is asked for once; a network failure is
/// asked for again on the next refresh.
struct EpisodeLookupTests {
    static let record = Data(#"{"name": "Shannen SP", "location_long": "Lisbon"}"#.utf8)

    @Test func foundRecord() {
        #expect(NTS.lookup(data: Self.record, status: 200) == .found(NTS.Episode(name: "Shannen SP", location: "Lisbon")))
    }

    @Test(arguments: [
        (Data(#"{"name": ""}"#.utf8), 200),
        (Data("<html>".utf8), 200),
        (Data(), 404),
        (record, 410),
    ])
    func nothingToAskForAgain(data: Data, status: Int) {
        #expect(NTS.lookup(data: data, status: status) == .nothing)
    }

    @Test func failuresGetAnotherGo() {
        #expect(NTS.lookup(data: nil, status: nil) == .failed)
        #expect(NTS.lookup(data: Self.record, status: 503) == .failed)
        #expect(NTS.lookup(data: Self.record, status: 429) == .failed)
    }
}

/// Poll a minute apart, or 4 seconds after the next show change if that's
/// sooner, never more often than every 5 seconds.
struct RefreshDelayTests {
    @Test(arguments: [
        (nil as Double?, 60.0),
        (120, 60),
        (30, 34),
        (0, 5),
        (-10, 5),
    ])
    func delay(toChange: Double?, expected: Double) {
        #expect(Radio.refreshDelay(secondsToNextChange: toChange) == expected)
    }
}

/// Doubled spaces and hyphenated titles from the live endpoint.
struct TitleSettingTests {
    @Test func doubledSpaceAfterWithStillJoins() {
        #expect("Soup To Nuts w/  Maï-Linh".keepingConnectorsTogether == "Soup To Nuts w/\u{00A0}Maï-Linh")
        #expect("A  B".keepingConnectorsTogether == "A B")
    }

    @Test func episodeNamesKeepShortCompoundsTogether() {
        #expect(NTS.episodeName(from: Data(#"{"name": "Lo-Fi Hip-Hop Hour"}"#.utf8)) == "Lo-\u{2060}Fi Hip-\u{2060}Hop Hour")
    }

    @Test func broadcastTitlesKeepShortCompoundsTogether() throws {
        let live = Data("""
        {"results": [{"channel_name": "1", "now": {
          "broadcast_title": "LO-FI CLUB w/ SOMEONE",
          "start_timestamp": "2026-12-04T11:00:00Z", "end_timestamp": "2026-12-04T13:00:00Z",
          "embeds": []
        }}]}
        """.utf8)
        let schedule = try #require(NTS.decode(live)["1"])
        #expect(schedule.now.title == "Lo-\u{2060}Fi Club w/\u{00A0}Someone")
    }
}
