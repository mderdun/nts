import Foundation
import Testing
@testable import Tuner

/// The schedule moves on by the clock: at 13:00 the 13:00 show is on, even
/// if nts.live still lists the 11:00 one as now.
struct ScheduleClockTests {
    static func at(_ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        // 4 December 2026, UTC.
        Date(timeIntervalSince1970: 1_796_342_400 + Double(hour * 3600 + minute * 60 + second))
    }

    static func show(_ title: String, _ start: Int, _ end: Int) -> Show {
        Show(title: title, location: nil, start: at(start), end: at(end), artwork: nil, page: nil)
    }

    // 11–13, then 13–14 and 14–15.
    let schedule = Schedule(
        now: show("Soup To Nuts", 11, 13),
        upcoming: [show("Fierceness Academy", 13, 14), show("Freewater", 14, 15)]
    )

    @Test func beforeTheHourNothingMoves() {
        let current = schedule.current(at: Self.at(12, 59, 59))
        #expect(current == schedule)
    }

    @Test func onTheHourTheNextShowIsOn() {
        let current = schedule.current(at: Self.at(13))
        #expect(current.now.title == "Fierceness Academy")
        #expect(current.upcoming.map(\.title) == ["Freewater"])
    }

    @Test func skipsEveryShowThatHasEnded() {
        let current = schedule.current(at: Self.at(14, 30))
        #expect(current.now.title == "Freewater")
        #expect(current.upcoming.isEmpty)
    }

    /// Past the end of everything listed, the last show stays rather than
    /// the schedule going blank; the next refresh brings a new list.
    @Test func pastTheEndKeepsTheLastShow() {
        let current = schedule.current(at: Self.at(16))
        #expect(current.now.title == "Freewater")
        #expect(current.upcoming.isEmpty)
    }

    /// The clock running behind the schedule changes nothing.
    @Test func beforeNowStartsNothingMoves() {
        #expect(schedule.current(at: Self.at(10)) == schedule)
    }
}
