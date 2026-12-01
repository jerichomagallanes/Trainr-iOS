import Foundation

nonisolated struct WeekProgressUi: Identifiable, Equatable, Sendable {
    var planID: UUID
    var weekNumber: Int
    var completedDays: Int
    var totalDays: Int
    var status: WeekStatus
    var startDate: Date
    var endDate: Date
    // What the week's sessions took, added up from the ones that were timed to
    // an end. Nil when none was, which is every week trained before sessions
    // were timed: no figure is better than a nought.
    var trainedMinutes: Int?

    var id: UUID { planID }

    var hasTraining: Bool { completedDays > 0 }

    var completionPercentage: Int {
        guard totalDays > 0 else { return 0 }
        return Int((Double(completedDays) * 100 / Double(totalDays)).rounded())
    }
}
