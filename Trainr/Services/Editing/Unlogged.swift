import Foundation

nonisolated extension WorkoutDay {

    // A workout as it was planned and nothing of how it went: the same
    // movements asking the same of every set, under identities of its own.
    // What a copy of a workout is, whether it lands on another day or in
    // another week.
    func unlogged() -> WorkoutDay {
        var copy = self
        copy.id = UUID()
        copy.status = .notStarted
        copy.completedAt = nil
        copy.startedAt = nil
        // A substitute was for the day it was swapped in on, and the movement
        // it stood in for is still in the plan.
        copy.exercises = exercises.filter { $0.addedBy == nil }.map { $0.unlogged() }
        return copy
    }
}

nonisolated extension WorkoutExercise {

    func unlogged() -> WorkoutExercise {
        var copy = self
        copy.id = UUID()
        copy.isCompleted = false
        copy.sets = sets.enumerated().map { index, set in
            var blank = set
            blank.id = UUID()
            blank.setNumber = index + 1
            blank.actualReps = nil
            blank.actualWeightKg = nil
            blank.actualSeconds = nil
            blank.isCompleted = false
            blank.actualOrigin = .none
            // Cut for one day by that day's adjustment, and back in the plan.
            blank.omittedBy = nil
            return blank
        }
        return copy
    }
}
