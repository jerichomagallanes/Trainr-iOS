import Foundation

// What a movement added by hand starts with. The engine that writes a week
// answers, so a movement the client has trained arrives one step on from where
// they left it, and one they have not arrives as the same estimate a written
// week would open with. An empty row would ask them for a number the app
// already has a better guess at than they do.
nonisolated struct ExercisePrefill: Sendable {

    private let catalog: any ExerciseCatalog

    init(catalog: any ExerciseCatalog) {
        self.catalog = catalog
    }

    func exercise(
        for key: String,
        user: UserProfile,
        // Every stored week, in any order.
        history: [WeeklyPlan],
        now: Date,
        // Replacing a movement keeps the shape it sat in.
        sets: Int? = nil,
        restSeconds: Int? = nil
    ) -> WorkoutExercise? {
        guard let movement = catalog[key] else { return nil }
        let target = ProgressionEngine.next(ProgressionRequest(
            user: user,
            exercise: movement,
            history: ExerciseHistory.from(history, exerciseKey: key),
            sets: sets ?? Self.openingSets(for: movement),
            now: now,
            cautioned: !InjuryGuard.cautions(for: movement, injuries: user.injuries).isEmpty
        ))
        guard let last = target.sets.last else { return nil }
        // The engine may answer with fewer sets than it was asked for, after a
        // month away for one. The count here is the client's to choose, so it
        // is the one they are given and the engine only fills it.
        let asked = sets ?? target.sets.count
        let filled = (1...max(asked, 1)).map { number in
            var set = target.sets.indices.contains(number - 1) ? target.sets[number - 1] : last
            set.id = UUID()
            set.setNumber = number
            // A first weight is estimated from what is known about a movement,
            // and about one of the client's own nothing is: the weight is left
            // for them to write, and next week follows what they lifted.
            if movement.isOwn, target.isEstimate { set.targetWeightKg = nil }
            return set
        }
        return WorkoutExercise(
            exerciseKey: movement.key,
            name: movement.name,
            measure: movement.measure,
            sets: filled,
            setCount: filled.count,
            restTime: restSeconds ?? SessionBudget.restSeconds(for: user.fitnessGoal, role: movement.role)
        )
    }

    // A block of conditioning or a stretch is done once; everything counted,
    // and a hold, is done three times, which is where every goal's own table
    // puts a movement that is neither first nor last in the session.
    private static func openingSets(for movement: CatalogExercise) -> Int {
        let isOneBlock = movement.role == .timed &&
            (movement.primary == .cardio || movement.pattern == .conditioning
                || movement.pattern == .mobility)
        return isOneBlock ? 1 : openingSetCount
    }

    private static let openingSetCount = 3
}
