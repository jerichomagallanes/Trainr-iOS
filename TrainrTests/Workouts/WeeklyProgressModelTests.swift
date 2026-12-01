import Foundation
import Testing
@testable import Trainr

@Suite("Weekly progress")
struct WeeklyProgressModelTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(
        _ number: Int, _ status: WorkoutStatus, performed: Bool? = nil
    ) -> WorkoutDay {
        WorkoutDay(
            dayNumber: number, title: "Day \(number)", status: status,
            duration: 45, exerciseCount: 4,
            exercises: [
                WorkoutExercise(
                    name: "Movement", isCompleted: performed ?? (status == .completed)
                )
            ]
        )
    }

    private func plan(_ days: [WorkoutDay], start: Date, week: Int = 1) -> WeeklyPlan {
        WeeklyPlan(
            userID: UUID(), weekNumber: week, title: "Week \(week)",
            startDate: start, workoutDays: days
        )
    }

    private var monday: Date {
        calendar.date(from: DateComponents(year: 2026, month: 9, day: 7))!
    }

    private func progress(_ plan: WeeklyPlan, daysLater: Int) -> WeekProgressUi {
        WeeklyProgressModel.progress(
            of: plan,
            now: calendar.date(byAdding: .day, value: daysLater, to: monday)!,
            calendar: calendar
        )
    }

    @Test("Every day done is a completed week, whenever it is read")
    func allDoneIsCompleted() {
        let done = plan([day(1, .completed), day(3, .completed)], start: monday)
        #expect(progress(done, daysLater: 1).status == .completed)
        #expect(progress(done, daysLater: 30).status == .completed)
    }

    // Finishing early closes the day whatever was logged, and a day nobody
    // trained is not a day of training.
    @Test("A day closed with nothing performed is not a completed day")
    func aDayClosedWithNothingPerformedIsNotACompletedDay() {
        let closedEarly = plan(
            [day(1, .completed, performed: false), day(3, .completed)], start: monday
        )
        let read = progress(closedEarly, daysLater: 2)

        #expect(read.completedDays == 1)
        #expect(read.completionPercentage == 50)
        #expect(read.status == .inProgress)
    }

    // Sets ticked without finishing their exercise are still training, and the
    // week's percentage has to say so.
    @Test("A day closed early with sets logged is a completed day")
    func aDayClosedEarlyWithSetsLoggedIsACompletedDay() {
        var partlyTrained = day(1, .completed, performed: false)
        partlyTrained.exercises[0].sets = [
            ExerciseSet(setNumber: 1, isCompleted: true),
            ExerciseSet(setNumber: 2, isCompleted: false)
        ]
        let read = progress(plan([partlyTrained, day(3, .notStarted)], start: monday), daysLater: 2)

        #expect(read.completedDays == 1)
    }

    @Test("A week still running is in progress, however little got done")
    func openWeekIsInProgress() {
        let started = plan([day(1, .completed), day(3, .notStarted)], start: monday)
        #expect(progress(started, daysLater: 2).status == .inProgress)

        let untouched = plan([day(1, .notStarted)], start: monday)
        #expect(progress(untouched, daysLater: 2).status == .inProgress)
    }

    @Test("A week whose dates have passed is skipped when empty, part-done when not")
    func pastWeeksSayWhichKind() {
        let empty = plan([day(1, .notStarted), day(3, .notStarted)], start: monday)
        #expect(progress(empty, daysLater: 8).status == .skipped)

        let partial = plan([day(1, .completed), day(3, .notStarted)], start: monday)
        #expect(progress(partial, daysLater: 8).status == .notCompleted)
    }

    @Test("A week that has not begun is upcoming until something is logged in it")
    func futureWeeks() {
        let ahead = plan(
            [day(1, .notStarted)],
            start: calendar.date(byAdding: .day, value: 7, to: monday)!
        )
        #expect(progress(ahead, daysLater: 1).status == .upcoming)

        let early = plan(
            [day(1, .completed), day(3, .notStarted)],
            start: calendar.date(byAdding: .day, value: 7, to: monday)!
        )
        #expect(progress(early, daysLater: 1).status == .inProgress)
    }

    // What the week's sessions took: the sum of the minutes each workout's
    // card shows, from the ones that were timed to an end.
    @Test("A week's trained time is what its timed sessions took")
    func aWeeksTrainedTime() {
        let nine = monday.addingTimeInterval(9 * 3600)
        var first = day(1, .completed)
        first.startedAt = nine
        first.completedAt = nine.addingTimeInterval(41 * 60)
        var second = day(2, .completed)
        second.startedAt = nine
        second.completedAt = nine.addingTimeInterval(52 * 60 + 1)

        let week = progress(plan([first, second, day(3, .notStarted)], start: monday), daysLater: 3)

        #expect(week.trainedMinutes == 41 + 53)
    }

    // Weeks trained before sessions were timed have no figure, not a nought.
    @Test("A week with no timed session has no trained time")
    func anUntimedWeekHasNoTrainedTime() {
        var underWay = day(2, .inProgress)
        underWay.startedAt = monday

        let week = progress(plan([day(1, .completed), underWay], start: monday), daysLater: 3)

        #expect(week.trainedMinutes == nil)
    }

    @Test("A length reads in minutes under an hour, and in hours after")
    func lengthsRead() {
        #expect(WeekProgressCard.length(of: 41) == "41 mins")
        #expect(WeekProgressCard.length(of: 94) == "1 h 34 min")
        #expect(WeekProgressCard.length(of: 120) == "2 h")
    }

    @Test("The week runs from its start to the seventh day")
    func datesSpanTheWeek() {
        let week = progress(plan([day(1, .notStarted)], start: monday), daysLater: 1)
        #expect(week.startDate == monday)
        #expect(week.endDate == calendar.date(byAdding: .day, value: 6, to: monday)!)
    }

    @Test("Completion is a percentage of the days the week actually has")
    func percentageFollowsTheDays() {
        let week = progress(
            plan([day(1, .completed), day(3, .completed), day(5, .notStarted)], start: monday),
            daysLater: 1
        )
        #expect(week.completedDays == 2)
        #expect(week.totalDays == 3)
        #expect(week.completionPercentage == 67)
        #expect(week.hasTraining)
    }

    @Test("A week with no days is not a divide by zero")
    func emptyWeek() {
        let week = progress(plan([], start: monday), daysLater: 1)
        #expect(week.completionPercentage == 0)
        #expect(!week.hasTraining)
    }
}
