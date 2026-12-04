import Foundation
import Testing
@testable import Tuner

/// A cut-off schedule title scrolls to its end at 30pt a second.
struct MarqueeTests {
    @Test func scrollsJustFarEnoughToShowTheEnd() {
        #expect(Marquee.plan(textWidth: 300, available: 250) == Marquee.Plan(distance: 50, duration: 50.0 / 30))
        #expect(Marquee.plan(textWidth: 1000, available: 250) == Marquee.Plan(distance: 750, duration: 25))
    }

    @Test(arguments: [
        (250.0, 250.0), // fits exactly
        (120.0, 250.0), // fits
        (250.6, 250.0), // over by less than a point: rounding, not a cut
        (300.0, 0.0),   // not laid out yet
    ])
    func noScrollWhenItFits(textWidth: Double, available: Double) {
        #expect(Marquee.plan(textWidth: textWidth, available: available) == nil)
    }
}

/// A sideways two-finger swipe of 40pt flips the schedule once. A gesture
/// that starts vertical stays a scroll of the list.
struct SwipeTrackerTests {
    @Test func leftSwipeFiresOnceItPassesFortyPoints() {
        var tracker = SwipeTracker()
        #expect(tracker.track(.began, dx: 0, dy: 0) == nil)
        #expect(tracker.track(.changed, dx: -15, dy: 0) == nil)
        #expect(tracker.track(.changed, dx: -15, dy: 0) == nil)
        #expect(tracker.track(.changed, dx: -15, dy: 0) == .left)
    }

    @Test func rightSwipeWithALittleWobble() {
        var tracker = SwipeTracker()
        _ = tracker.track(.began, dx: 0, dy: 0)
        #expect(tracker.track(.changed, dx: 20, dy: 2) == nil)
        #expect(tracker.track(.changed, dx: 20, dy: 2) == .right)
    }

    @Test func onlyOncePerGesture() {
        var tracker = SwipeTracker()
        _ = tracker.track(.began, dx: 0, dy: 0)
        #expect(tracker.track(.changed, dx: -50, dy: 0) == .left)
        #expect(tracker.track(.changed, dx: -50, dy: 0) == nil)
        #expect(tracker.track(.ended, dx: 0, dy: 0) == nil)
        // A new gesture can swipe again.
        _ = tracker.track(.began, dx: 0, dy: 0)
        #expect(tracker.track(.changed, dx: 50, dy: 0) == .right)
    }

    @Test func aVerticalStartStaysAScroll() {
        var tracker = SwipeTracker()
        _ = tracker.track(.began, dx: 0, dy: 0)
        #expect(tracker.track(.changed, dx: 0, dy: 12) == nil)
        #expect(tracker.track(.changed, dx: -60, dy: 0) == nil)
    }

    @Test func tooShortOrTooDiagonalDoesNothing() {
        var short = SwipeTracker()
        _ = short.track(.began, dx: 0, dy: 0)
        #expect(short.track(.changed, dx: -30, dy: 0) == nil)
        #expect(short.track(.ended, dx: 0, dy: 0) == nil)

        // 50 across and 30 down: not twice as far across as down.
        var diagonal = SwipeTracker()
        _ = diagonal.track(.began, dx: 0, dy: 0)
        #expect(diagonal.track(.changed, dx: -50, dy: -30) == nil)
    }
}

/// The episode record also says where most later shows are from.
struct EpisodeLocationTests {
    @Test(arguments: [
        (#"{"name": "MARTHA: 2026 Favourites Part 1", "location_long": "London"}"#, NTS.Episode(name: "MARTHA: 2026 Favourites Part 1", location: "London")),
        (#"{"name": "Shannen SP", "location_long": null}"#, NTS.Episode(name: "Shannen SP", location: nil)),
        (#"{"name": "", "location_long": "São Paulo"}"#, NTS.Episode(name: nil, location: "São Paulo")),
        (#"{"name": "x", "location_long": "  "}"#, NTS.Episode(name: "x", location: nil)),
    ])
    func readsNameAndPlace(json: String, expected: NTS.Episode) {
        #expect(NTS.episode(from: Data(json.utf8)) == expected)
    }

    @Test func nothingUsable() {
        #expect(NTS.episode(from: Data(#"{"name": "", "location_long": null}"#.utf8)) == nil)
    }

    @Test func fillsAMissingPlaceButKeepsOneNTSSent() {
        let url = URL(string: "https://www.nts.live/api/v2/shows/martha/episodes/martha-4th-december-2026")!
        let date = Date(timeIntervalSince1970: 1_796_389_200)
        func show(_ location: String?) -> Show {
            Show(title: "Martha", location: location, start: date, end: date.addingTimeInterval(3600), artwork: nil, page: nil, nameSource: url)
        }
        let episode = NTS.Episode(name: "MARTHA", location: "London")
        let filled = Schedule(now: show(nil), upcoming: [])
            .named([url: episode])
        #expect(filled.now.title == "MARTHA")
        #expect(filled.now.location == "London")
        let kept = Schedule(now: show("Lisbon"), upcoming: []).named([url: episode])
        #expect(kept.now.location == "Lisbon")
    }
}
