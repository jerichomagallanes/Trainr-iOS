import Foundation

nonisolated extension WorkoutDay {

    // A day is stored with its length, its exercise count and its kit beside
    // it, so a card can be drawn without reading the exercises. The generator
    // fills those from its own output; a day shaped by hand has to be given
    // the same three by the same arithmetic, or the card describes a workout
    // that is no longer the one inside it.
    func described(for user: UserProfile, catalog: any ExerciseCatalog) -> WorkoutDay {
        var day = self
        day.exercises = exercises.map { exercise in
            var timed = exercise
            timed.setCount = exercise.sets.count
            timed.durationMinutes = SessionEstimate.exerciseMinutes(
                exercise, user: user, scope: .wholeSession, catalog: catalog,
                restsBetweenSets: SessionEstimate.restsBetweenSets(self, exercise)
            ) ?? 0
            return timed
        }
        day.duration = SessionEstimate.minutes(day, user: user, scope: .wholeSession, catalog: catalog)
        day.exerciseCount = day.exercises.count
        var kit: [String] = []
        for item in day.exercises.compactMap({ catalog[$0.exerciseKey]?.equipment })
            .filter({ $0 != Equipment.none })
            .map(\.catalogDisplayText) where !kit.contains(item) {
            kit.append(item)
        }
        day.equipment = kit
        return day
    }
}
