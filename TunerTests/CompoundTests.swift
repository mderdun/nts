import Testing
@testable import Tuner

/// The dial broke Low Key's blurb as "lo-" | "fi hip-hop". A word joiner
/// after the hyphen of a short compound keeps it on one line.
struct CompoundTests {
    static let wj = "\u{2060}"

    @Test(arguments: [
        ("lo-fi hip-hop", "lo-\(wj)fi hip-\(wj)hop"),
        ("sophisti-pop for poolsides", "sophisti-\(wj)pop for poolsides"),
        ("Oddball post-punk", "Oddball post-punk"),
        ("many mind-expanding variations", "many mind-expanding variations"),
        ("R’n’B", "R’n’B"),
        ("A - B", "A - B"),
        ("-fi", "-fi"),
        ("lo-", "lo-"),
        ("", ""),
    ])
    func joinsShortCompounds(input: String, expected: String) {
        #expect(input.keepingShortCompoundsTogether == expected)
    }

    @Test @MainActor func lowKeysBlurbKeepsLoFiTogether() throws {
        let lowKey = try #require(Station.all.first { $0.id == "low-key" })
        #expect(lowKey.blurb.contains("lo-\(Self.wj)fi"))
    }
}
