import Foundation
import SwiftData

// What the store does for a week shaped by hand, kept beside the store rather
// than inside it: the editor's writes, the history a movement's page reads,
// and the movements the client made themselves.
extension TrainingStore {

    // A movement as a record, its sets with it.
    func exerciseRecord(_ exercise: WorkoutExercise, position: Int) -> WorkoutExerciseRecord {
        let stored = WorkoutExerciseRecord(exercise, position: position)
        stored.sets = exercise.sets.map(ExerciseSetRecord.init)
        return stored
    }

    // MARK: - Shaping the week by hand

    // The day as the client left the editor, written over the day as stored.
    // One save, because an edit half written is a workout whose movements have
    // lost their sets. Records the edit kept are changed in place, so a set
    // already logged keeps its numbers and whatever points at it still does;
    // only what the client removed is deleted. The week becomes theirs with it.
    func saveEditedDay(_ day: WorkoutDay, planID: UUID, editedAt: Date = Date()) throws {
        guard let plan = try planRecord(id: planID) else { throw StoreError.noSuchPlan(planID) }
        try saving {
            if let record = try dayRecord(id: day.id) {
                record.dayNumber = day.dayNumber
                record.title = day.title
                record.status = day.status.rawValue
                record.duration = day.duration
                record.exerciseCount = day.exerciseCount
                record.equipment = day.equipment
                record.completedAt = day.completedAt
                record.startedAt = day.startedAt

                let kept = Set(day.exercises.map(\.id))
                for stale in record.exercises where !kept.contains(stale.id) {
                    context.delete(stale)
                }
                for (position, exercise) in day.exercises.enumerated() {
                    if let stored = record.exercises.first(where: { $0.id == exercise.id }) {
                        stored.apply(exercise, position: position)
                        saveEditedSets(of: exercise, into: stored)
                    } else {
                        let added = exerciseRecord(exercise, position: position)
                        added.day = record
                        context.insert(added)
                    }
                }
            } else {
                let record = dayRecord(day)
                record.plan = plan
                context.insert(record)
            }
            plan.origin = PlanOrigin.custom.rawValue
            plan.updatedAt = editedAt
        }
    }

    // Changed in place rather than replaced: a set's record is what an
    // adjustment and a logged number both hang on.
    private func saveEditedSets(of exercise: WorkoutExercise, into stored: WorkoutExerciseRecord) {
        let kept = Set(exercise.sets.map(\.id))
        for stale in stored.sets where !kept.contains(stale.id) {
            context.delete(stale)
        }
        for set in exercise.sets {
            if let record = stored.sets.first(where: { $0.id == set.id }) {
                record.apply(set)
            } else {
                let added = ExerciseSetRecord(set)
                added.exercise = stored
                context.insert(added)
            }
        }
    }

    // Removing a workout is an edit to the week like any other, so the week
    // becomes the client's in the same save.
    func deleteDays(ids: [UUID], planID: UUID, editedAt: Date = Date()) throws {
        guard let plan = try planRecord(id: planID) else { throw StoreError.noSuchPlan(planID) }
        let doomed = plan.days.filter { ids.contains($0.id) }
        guard !doomed.isEmpty else { return }
        try saving {
            try detachNotes(from: doomed)
            for day in doomed { context.delete(day) }
            plan.origin = PlanOrigin.custom.rawValue
            plan.updatedAt = editedAt
        }
    }

    // Every set of one movement that was actually performed, newest session
    // first. A ticked set with nothing typed logged its prescription, which is
    // the rule progression reads it by, so the target stands in for the
    // number. Omitted sets were never part of the session they were cut from.
    func exerciseSessions(userID: UUID, exerciseKey: String) throws -> [ExerciseSession] {
        let candidates = try context.fetch(
            FetchDescriptor<WorkoutExerciseRecord>(
                predicate: #Predicate { $0.exerciseKey == exerciseKey }
            )
        )
        return candidates
            .compactMap { record -> ExerciseSession? in
                guard let day = record.day, let plan = day.plan, plan.user?.id == userID else {
                    return nil
                }
                let performed = record.sets
                    .filter { $0.isCompleted && $0.omittedBy == nil }
                    .sorted { $0.setNumber < $1.setNumber }
                    .map {
                        PerformedSet(
                            setNumber: $0.setNumber,
                            reps: $0.actualReps ?? $0.targetReps,
                            weightKg: $0.actualWeightKg ?? $0.targetWeightKg,
                            seconds: $0.actualSeconds ?? $0.targetSeconds
                        )
                    }
                guard !performed.isEmpty else { return nil }
                return ExerciseSession(
                    dayID: day.id,
                    title: day.title,
                    weekNumber: plan.weekNumber,
                    dayNumber: day.dayNumber,
                    weekStart: plan.startDate,
                    weekCreatedAt: plan.createdAt,
                    measure: ExerciseMeasure(rawValue: record.measure) ?? .reps,
                    sets: performed
                )
            }
            .sorted { ($0.weekNumber, $0.dayNumber) > ($1.weekNumber, $1.dayNumber) }
    }

    // The movements trained most recently, each once. Ordered by the week and
    // day they sit in rather than by a clock: a day's date is the plan's.
    func recentExerciseKeys(userID: UUID, limit: Int) throws -> [String] {
        guard let owner = try userRecord(id: userID) else { return [] }
        var latest: [String: Int] = [:]
        for plan in owner.plans {
            for day in plan.days {
                let placed = plan.weekNumber * 10 + day.dayNumber
                for exercise in day.exercises where exercise.sets.contains(where: \.isCompleted) {
                    latest[exercise.exerciseKey] = max(latest[exercise.exerciseKey] ?? 0, placed)
                }
            }
        }
        return latest
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(limit)
            .map(\.key)
    }

    // MARK: - The session clock

    // Only the moment the session began: nothing else about the day is this
    // write's to decide.
    func setSessionStart(_ startedAt: Date?, dayID: UUID) throws {
        guard let record = try dayRecord(id: dayID) else { return }
        record.startedAt = startedAt
        try context.save()
    }

    // MARK: - The client's own movements

    func ownExercises() throws -> [OwnExerciseRow] {
        try context.fetch(FetchDescriptor<CustomExerciseRecord>(sortBy: [SortDescriptor(\.createdAt)]))
            .map {
                OwnExerciseRow(
                    key: $0.exerciseKey, name: $0.name, equipment: $0.equipment,
                    primaryMuscle: $0.primaryMuscle, measure: $0.measure,
                    isRetired: $0.retiredAt != nil
                )
            }
    }

    func insertOwnExercise(_ row: OwnExerciseRow, createdAt: Date) throws {
        context.insert(
            CustomExerciseRecord(
                exerciseKey: row.key, name: row.name, equipment: row.equipment,
                primaryMuscle: row.primaryMuscle, measure: row.measure, createdAt: createdAt
            )
        )
        try context.save()
    }

    // Only one still on the list: a deleted movement is not changed. Every
    // workout that has it, logged or not, takes the new name in the same
    // save, because it is the same movement and half a rename would leave it
    // called one thing on its page and another in the workouts.
    func updateOwnExercise(_ row: OwnExerciseRow) throws -> Bool {
        let key = row.key
        let matching = FetchDescriptor<CustomExerciseRecord>(
            predicate: #Predicate { $0.exerciseKey == key && $0.retiredAt == nil }
        )
        guard let record = try context.fetch(matching).first else { return false }
        record.name = row.name
        record.equipment = row.equipment
        record.primaryMuscle = row.primaryMuscle
        record.measure = row.measure
        let uses = FetchDescriptor<WorkoutExerciseRecord>(predicate: #Predicate { $0.exerciseKey == key })
        try context.fetch(uses).forEach { $0.name = row.name }
        try context.save()
        return true
    }

    func workoutsUse(exerciseKey key: String) throws -> Bool {
        try context.fetchCount(
            FetchDescriptor<WorkoutExerciseRecord>(predicate: #Predicate { $0.exerciseKey == key })
        ) > 0
    }

    func retireOwnExercise(key: String, at date: Date) throws {
        let matching = FetchDescriptor<CustomExerciseRecord>(
            predicate: #Predicate { $0.exerciseKey == key }
        )
        try context.fetch(matching).forEach { $0.retiredAt = date }
        try context.save()
    }
}
