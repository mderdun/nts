import Foundation
import Testing
@testable import Tuner

/// Later slots only have a shouted broadcast_title. Their episode record has
/// the show's own name: "SHANNEN SP" is "Shannen SP", not "Shannen Sp".
struct EpisodeNameTests {
    static let shannen = URL(string: "https://www.nts.live/api/v2/shows/shannensp/episodes/shannensp-4th-december-2026")!
    static let olums = URL(string: "https://www.nts.live/api/v2/shows/freewater/episodes/freewater-4th-december-2026")!

    /// Two channels' worth of the live endpoint, trimmed: `now` has details,
    /// `next` doesn't (embeds is an empty array) and links to its episode.
    static let live = Data("""
    {"results": [{
      "channel_name": "1",
      "now": {
        "broadcast_title": "SOUP TO NUTS w/ Maï-Linh",
        "start_timestamp": "2026-12-04T11:00:00Z", "end_timestamp": "2026-12-04T13:00:00Z",
        "embeds": {"details": {"name": "Soup To Nuts w/ Maï-Linh", "show_alias": "soup-to-nuts", "episode_alias": "soup-to-nuts-4th-december-2026"}},
        "links": [{"href": "https://www.nts.live/api/v2/shows/soup-to-nuts/episodes/soup-to-nuts-4th-december-2026"}]
      },
      "next": {
        "broadcast_title": "SHANNEN SP",
        "start_timestamp": "2026-12-04T13:00:00Z", "end_timestamp": "2026-12-04T14:00:00Z",
        "embeds": [],
        "links": [{"href": "\(shannen.absoluteString)"}]
      }
    }]}
    """.utf8)

    @Test func onlyGuessedTitlesGetANameSource() throws {
        let schedule = try #require(NTS.decode(Self.live)["1"])
        #expect(schedule.now.nameSource == nil)
        #expect(schedule.next?.title == "Shannen Sp")
        #expect(schedule.next?.nameSource == Self.shannen)
    }

    @Test(arguments: [
        (#"{"name": "Shannen SP", "description": "…"}"#, "Shannen SP"),
        // Trailing space as NTS sends it; connectors joined like any title.
        (#"{"name": "Up Ya Archives w/ Tim Reaper & Harmony "}"#, "Up Ya Archives w/\u{00A0}Tim Reaper &\u{00A0}Harmony"),
        (#"{"name": "Bibio &amp; Dorian Concept"}"#, "Bibio &\u{00A0}Dorian Concept"),
        // The artist's own capitals stay.
        (#"{"name": "Freewater w/ OLUMS"}"#, "Freewater w/\u{00A0}OLUMS"),
    ])
    func readsTheName(json: String, expected: String) {
        #expect(NTS.episodeName(from: Data(json.utf8)) == expected)
    }

    @Test(arguments: [#"{"name": ""}"#, #"{"name": "   "}"#, #"{"title": "x"}"#, "not json"])
    func noUsableName(json: String) {
        #expect(NTS.episodeName(from: Data(json.utf8)) == nil)
    }

    @Test func namesReplaceGuessedTitlesOnly() {
        let date = Date(timeIntervalSince1970: 1_796_389_200)
        func show(_ title: String, _ source: URL?) -> Show {
            Show(title: title, location: nil, start: date, end: date.addingTimeInterval(3600), artwork: nil, page: nil, nameSource: source)
        }
        let schedule = Schedule(
            now: show("Shannen Sp", Self.shannen),
            upcoming: [show("Freewater w/\u{00A0}Olums", Self.olums), show("Soup To Nuts", nil)]
        )
        let named = schedule.named([Self.shannen: NTS.Episode(name: "Shannen SP", location: nil)])
        #expect(named.now.title == "Shannen SP")
        // No name yet: the softened title stays.
        #expect(named.upcoming.map(\.title) == ["Freewater w/\u{00A0}Olums", "Soup To Nuts"])
    }
}
