import Foundation

nonisolated struct WeeklyPlan: Identifiable, Equatable, Sendable {
    var id = UUID()
    var userID: UUID
    var weekNumber: Int
    var title: String
    // Midnight UTC on the calendar date the week begins, not local midnight: a
    // week's dates are the plan's and must not move with the phone. A day's
    // date is this plus dayNumber - 1 days.
    var startDate: Date?
    var workoutDays: [WorkoutDay] = []
    var createdAt = Date()
    var updatedAt = Date()
    var origin = PlanOrigin.generated
}

// Who shaped the week, which decides what the week after it is. A week the app
// wrote is rebuilt around the client's answers and keeps its movements only
// while each still has a place. A week the client changed by hand is theirs:
// the next one keeps every workout, movement and set count exactly as they
// left it and only moves the numbers. The raw values are the ones Android
// stores, so the two apps spell a week's origin the same way.
nonisolated enum PlanOrigin: String, Codable, CaseIterable, Sendable {
    case generated = "GENERATED"
    case custom = "CUSTOM"
}

nonisolated struct WeekOutline: Identifiable, Equatable, Sendable {
    var id: UUID
    var weekNumber: Int
    var startDate: Date?
    var createdAt = Date()
    var days: [DayOutline] = []
}

nonisolated struct DayOutline: Identifiable, Equatable, Sendable {
    var id: UUID
    var dayNumber: Int
    var status = WorkoutStatus.notStarted
    var countsAsCompleted = false
}

nonisolated struct WorkoutDay: Identifiable, Equatable, Sendable {
    var id = UUID()
    var dayNumber: Int
    var title: String
    var status = WorkoutStatus.notStarted
    var duration: Int
    var exerciseCount: Int
    var equipment: [String] = []
    var exercises: [WorkoutExercise] = []
    var completedAt: Date?
    // When the first thing was done on the day: with completedAt, how long the
    // session took. Nil until something is done, and again once everything
    // done has been taken back.
    var startedAt: Date?

    var hasPerformedWork: Bool { exercises.contains(where: \.wasPerformed) }

    // Finishing early closes the day whatever was logged, so the status alone
    // would count a session nobody performed as a day of training.
    var countsAsCompleted: Bool { status == .completed && hasPerformedWork }
}

nonisolated struct WorkoutExercise: Identifiable, Equatable, Sendable {
    var id = UUID()
    // Canonical slug (goblet_squat) that history is matched on. The display
    // name may vary between weeks and locales; this must not.
    var exerciseKey = ""
    var name: String
    var measure = ExerciseMeasure.reps
    var sets: [ExerciseSet] = []
    var setCount: Int?
    var reps: String?
    var duration: String?
    // Not derived from the sets: ten minutes of five one-minute sets is not five.
    var durationMinutes = 0
    var restTime: Int?
    var equipment: [String] = []
    var videoTutorialURL: String?
    var isCompleted = false
    var notes = ""
    var addedBy: UUID?
    // The reps the client typed for this movement, kept apart from the targets
    // because those climb a rep before the load moves: without it, the week
    // the load goes up has no way to know which number to come back to.
    var pinnedReps: Int?
    // Movements that share a number are done back to back, one set of each,
    // with the rest taken after the last of them. Only the sharing means
    // anything: the number itself is never shown.
    var supersetGroup: Int?

    var isOmittedToday: Bool { !sets.isEmpty && sets.allSatisfy { $0.omittedBy != nil } }

    // A ticked set is work performed: an exercise never ticks itself until every
    // set is, and two of three sets logged is still a session that happened.
    var wasPerformed: Bool {
        !isOmittedToday && (isCompleted || sets.contains(where: \.isCompleted))
    }
}

nonisolated struct ExerciseSet: Identifiable, Equatable, Sendable {
    var id = UUID()
    var setNumber: Int
    var targetReps: Int?
    var targetWeightKg: Double?
    var targetSeconds: Int?
    var actualReps: Int?
    var actualWeightKg: Double?
    var actualSeconds: Int?
    var isCompleted = false
    var actualOrigin = ActualOrigin.none
    var omittedBy: UUID?
}

// The raw values are what exercise-catalog.json and the stored records spell.
nonisolated enum ExerciseMeasure: String, Codable, CaseIterable, Sendable {
    case weightAndReps = "WEIGHT_AND_REPS"
    case reps = "REPS"
    case duration = "DURATION"
}

nonisolated enum WorkoutStatus: String, Codable, CaseIterable, Sendable {
    case notStarted
    case inProgress
    case completed

    static func derived(performed: Int, of planned: Int) -> WorkoutStatus {
        switch performed {
        case 0: .notStarted
        case planned: .completed
        default: .inProgress
        }
    }
}
