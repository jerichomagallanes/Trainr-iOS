import Foundation

nonisolated struct ExerciseUi: Identifiable, Equatable, Sendable {
    var position: Int
    var exerciseID: UUID?
    // The catalog entry the movement is, or one of the client's own: what the
    // exercise page opens.
    var exerciseKey = ""
    var name: String
    var description: String
    var minutes: Int
    var measure = ExerciseMeasure.reps
    var sets: [ExerciseSet] = []
    // Today's adjustment hides these rows but storage still holds them, so
    // their numbers are taken and a new set may not reuse one.
    var omittedSetNumbers: [Int] = []
    var previousSets: [ExerciseSet] = []
    var videoURL: String?
    // What the movement trains and how to perform it, both owned by the
    // catalog rather than stored with the week.
    var primaryMuscle = ""
    var secondaryMuscles: [String] = []
    var steps: [String] = []
    // Every injury the client declared that this movement asks care with.
    var cautions: [Injury] = []
    var isCompleted = false
    // How long the countdown between this movement's sets runs. Zero is none.
    var restSeconds = 0
    // Movements that share a group are a superset; the letter is what the card
    // calls it, and is nil once the rest of the superset is not in today's
    // session.
    var supersetGroup: Int?
    var supersetLetter: Int?

    var id: Int { position }

    // A weight never lifted before is the app's guess from the profile, and
    // the card says so.
    var isEstimated: Bool {
        measure == .weightAndReps && previousSets.isEmpty && sets.contains { $0.targetWeightKg != nil }
    }
}
