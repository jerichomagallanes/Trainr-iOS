import Foundation
import Testing
@testable import Trainr

// The session as the plan sees it: the one under way, which the bar at the
// foot of the plan leads back into, and what a finished one took, which its
// card shows.
@Suite("A session, as the plan sees it")
struct PlanSessionTests {

    private let nine = Date(timeIntervalSince1970: 1_800_000_000)

    private func day(_ number: Int, startedAt: Date? = nil, completedAt: Date? = nil) -> WeeklyPlanDay {
        var day = WorkoutDay(dayNumber: number, title: "Day \(number)", duration: 30, exerciseCount: 1)
        day.startedAt = startedAt
        day.completedAt = completedAt
        day.status = completedAt != nil ? .completed : (startedAt != nil ? .inProgress : .notStarted)
        return WeeklyPlanDay(day: day, date: nine)
    }

    private func week(_ days: [WeeklyPlanDay], ended: Bool = false) -> WeeklyPlanState {
        var state = WeeklyPlanState()
        state.days = days
        state.weekHasEnded = ended
        state.hasPlan = true
        state.hasLoaded = true
        return state
    }

    @Test("A week nobody has started has no session under way")
    func anUnstartedWeekHasNoSession() {
        #expect(week([day(1), day(3)]).liveSession == nil)
    }

    @Test("A day begun and not finished is the session under way")
    func aDayBegunIsUnderWay() {
        let state = week([day(1), day(3, startedAt: nine)])

        #expect(state.liveSession?.day.dayNumber == 3)
        #expect(state.liveSession?.sessionClock?.isRunning == true)
    }

    @Test("A finished day is not under way")
    func aFinishedDayIsNotUnderWay() {
        let state = week([day(1, startedAt: nine, completedAt: nine.addingTimeInterval(2400)), day(3)])

        #expect(state.liveSession == nil)
    }

    // Its days are records: nothing on them is being trained.
    @Test("A week that is over has no session under way")
    func anEndedWeekHasNoSession() {
        #expect(week([day(1, startedAt: nine)], ended: true).liveSession == nil)
    }

    @Test("Of two sessions left open, the newest is the one under way")
    func theNewestOpenSessionWins() {
        let state = week([day(1, startedAt: nine), day(3, startedAt: nine.addingTimeInterval(3600))])

        #expect(state.liveSession?.day.dayNumber == 3)
    }

    @Test("A finished session knows what it took, in whole minutes and never fewer than one")
    func aFinishedSessionKnowsWhatItTook() {
        let long = day(1, startedAt: nine, completedAt: nine.addingTimeInterval(40 * 60 + 1))
        let short = day(1, startedAt: nine, completedAt: nine.addingTimeInterval(20))

        #expect(long.sessionClock?.tookMinutes == 41)
        #expect(short.sessionClock?.tookMinutes == 1)
    }

    // Nothing to show is better than a guess: a day finished before it was
    // timed, one still going, and one left standing for most of a day.
    @Test("A day that was not timed to an end took nothing the card can show")
    func anUntimedDayShowsNothing() {
        #expect(day(1, completedAt: nine).sessionClock?.tookMinutes == nil)
        #expect(day(1, startedAt: nine).sessionClock?.tookMinutes == nil)
        #expect(day(1, startedAt: nine, completedAt: nine.addingTimeInterval(9 * 3600))
            .sessionClock?.tookMinutes == nil)
    }
}
