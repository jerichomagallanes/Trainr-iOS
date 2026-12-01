import Foundation

// One performance of one movement, as the exercise page lists it. It carries
// the week's anchor rather than a date of its own: a day's date is the plan's,
// and is worked out the one way every other screen works it out.
nonisolated struct ExerciseSession: Identifiable, Equatable, Sendable {
    var dayID: UUID
    var title: String
    var weekNumber: Int
    var dayNumber: Int
    var weekStart: Date?
    var weekCreatedAt: Date
    var measure: ExerciseMeasure
    var sets: [PerformedSet]

    var id: UUID { dayID }
}

// What was done, never what was asked: a set nobody ticked is not here.
nonisolated struct PerformedSet: Equatable, Sendable {
    var setNumber: Int
    var reps: Int?
    var weightKg: Double?
    var seconds: Int?
}
