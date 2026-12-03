import Foundation

nonisolated extension WeeklyPlan {

    // A week with nothing in it yet, for a client who would rather fill it
    // than be handed one. It is theirs from the start, so the week after it
    // keeps whatever they put in.
    static func own(
        userID: UUID, weekNumber: Int, startingOn startDate: Date, title: String, now: Date = Date()
    ) -> WeeklyPlan {
        WeeklyPlan(
            userID: userID, weekNumber: weekNumber, title: title, startDate: startDate,
            workoutDays: [], createdAt: now, updatedAt: now, origin: .custom
        )
    }

    // Never shown: a week is called by its number on every screen. It only
    // has to be something, because a week is stored with a title.
    static let ownWeekTitle = "My week"
}
