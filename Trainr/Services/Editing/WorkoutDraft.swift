import Foundation

// A workout while it is being edited. Nothing here touches storage: the editor
// works on this copy and the stored day changes once, on save, or not at all.
// Every operation that is not allowed returns the draft unchanged, so a screen
// that forgets to hide a control cannot do through it what the rule forbids.
nonisolated struct WorkoutDraft: Equatable, Sendable {

    // Nil for a workout being built: it has no stored day yet.
    var dayID: UUID?
    var dayNumber: Int
    var title = ""
    var exercises: [DraftExercise] = []

    // Bounds, not tastes: past these a session is no longer one session.
    static let maxExercises = 20
    static let maxSets = 10
    static let maxTitleCharacters = 40
    static let maxRestSeconds = 600

    init(dayNumber: Int) {
        self.dayNumber = dayNumber
    }

    init(_ day: WorkoutDay) {
        dayID = day.id
        dayNumber = day.dayNumber
        title = day.title
        exercises = day.exercises.map { DraftExercise(exercise: $0) }
    }

    var isNew: Bool { dayID == nil }

    // A workout with nothing in it is not a shorter workout, and the plan has
    // its own way to take one away. A set with no reps or no time cannot be
    // saved either: ticking it in the session would log nothing at all, and a
    // set like that is one history cannot count. A weight may be left blank,
    // to be chosen at the bar.
    var canBeSaved: Bool { !exercises.isEmpty && !isMissingAnAmount }

    var isMissingAnAmount: Bool {
        exercises.contains { draft in
            draft.exercise.sets.contains { set in
                guard !set.isCompleted else { return false }
                return draft.exercise.measure == .duration
                    ? (set.targetSeconds ?? 0) < 1
                    : (set.targetReps ?? 0) < 1
            }
        }
    }

    var canTakeAnotherExercise: Bool { exercises.count < Self.maxExercises }

    var keysInUse: Set<String> { Set(exercises.map(\.exercise.exerciseKey)) }

    func renamed(_ title: String) -> WorkoutDraft {
        var draft = self
        draft.title = String(title.prefix(Self.maxTitleCharacters))
        return draft
    }

    // A movement is in a workout once. History, last week's numbers and
    // today's adjustment all find a movement by its key, and two of the same
    // in one day would leave each of them guessing which was meant.
    func adding(_ added: [WorkoutExercise]) -> WorkoutDraft {
        var draft = self
        var taken = keysInUse
        for exercise in added where draft.canTakeAnotherExercise && !taken.contains(exercise.exerciseKey) {
            taken.insert(exercise.exerciseKey)
            draft.exercises.append(DraftExercise(exercise: exercise))
        }
        return draft
    }

    // The new movement takes the old one's place and its own numbers: the two
    // do not share a load, so nothing of the old one's targets is carried.
    func replacing(_ id: UUID, with replacement: WorkoutExercise) -> WorkoutDraft {
        guard let index = exercises.firstIndex(where: { $0.id == id }),
              !exercises[index].isLocked else { return self }
        let target = exercises[index].exercise
        if replacement.exerciseKey != target.exerciseKey, keysInUse.contains(replacement.exerciseKey) {
            return self
        }
        var draft = self
        // The place it takes includes the superset it stood in.
        var placed = replacement
        placed.supersetGroup = target.supersetGroup
        draft.exercises[index] = DraftExercise(exercise: placed)
        return draft
    }

    func removing(_ id: UUID) -> WorkoutDraft {
        guard let index = exercises.firstIndex(where: { $0.id == id }),
              !exercises[index].isLocked else { return self }
        var draft = self
        draft.exercises.remove(at: index)
        return draft.withoutLoneSupersets()
    }

    // Zero is a choice, not a blank: no countdown between this movement's sets.
    func resting(_ id: UUID, seconds: Int) -> WorkoutDraft {
        changing(id) { $0.exercise.restTime = min(max(seconds, 0), Self.maxRestSeconds) }
    }

    // Done back to back with the movement chosen. Joining one that is already
    // in a superset joins that superset. Whichever of the two is joining moves
    // to sit beside the other, because a superset reads as one block and a
    // pair at opposite ends of the workout would not.
    func pairing(_ id: UUID, with partnerID: UUID) -> WorkoutDraft {
        guard id != partnerID,
              let joining = exercises.first(where: { $0.id == id }),
              let partner = exercises.first(where: { $0.id == partnerID })
        else { return self }
        let existing = partner.exercise.supersetGroup
        if let existing, existing == joining.exercise.supersetGroup { return self }

        let group = existing ?? ((exercises.compactMap(\.exercise.supersetGroup).max() ?? 0) + 1)
        // Joining an existing superset, the newcomer goes to its end. Starting
        // one, the movement that was chosen comes to the one it was chosen for.
        let (staying, moving) = existing != nil ? (partner, joining) : (joining, partner)
        var rest = exercises.filter { $0.id != moving.id }
        if let index = rest.firstIndex(where: { $0.id == staying.id }) {
            rest[index].exercise.supersetGroup = group
        }
        let after = rest.lastIndex {
            $0.id == staying.id || (existing != nil && $0.exercise.supersetGroup == existing)
        } ?? (rest.count - 1)
        var tagged = moving
        tagged.exercise.supersetGroup = group
        rest.insert(tagged, at: after + 1)

        var draft = self
        draft.exercises = rest
        return draft.withoutLoneSupersets()
    }

    func unpairing(_ id: UUID) -> WorkoutDraft {
        changing(id) { $0.exercise.supersetGroup = nil }.withoutLoneSupersets()
    }

    // A superset of one is not a superset.
    private func withoutLoneSupersets() -> WorkoutDraft {
        var sizes: [Int: Int] = [:]
        for group in exercises.compactMap(\.exercise.supersetGroup) { sizes[group, default: 0] += 1 }
        var draft = self
        for index in draft.exercises.indices {
            if let group = draft.exercises[index].exercise.supersetGroup, (sizes[group] ?? 0) < 2 {
                draft.exercises[index].exercise.supersetGroup = nil
            }
        }
        return draft
    }

    func moving(from: Int, to: Int) -> WorkoutDraft {
        guard from != to, exercises.indices.contains(from), exercises.indices.contains(to) else {
            return self
        }
        var draft = self
        draft.exercises.insert(draft.exercises.remove(at: from), at: to)
        return draft
    }

    // The new set asks what the last one asked, which is what anyone adding a
    // set means by it.
    func addingSet(to id: UUID) -> WorkoutDraft {
        changing(id) { draft in
            let sets = draft.exercise.sets
            guard sets.count < Self.maxSets else { return }
            let last = sets.last
            draft.exercise.sets.append(ExerciseSet(
                setNumber: (sets.map(\.setNumber).max() ?? 0) + 1,
                targetReps: last?.targetReps,
                targetWeightKg: last?.targetWeightKg,
                targetSeconds: last?.targetSeconds
            ))
        }
    }

    // A set that was performed is a record and stays; so does the last one,
    // because a movement with no sets is a movement to remove, not to empty.
    func removingSet(_ setNumber: Int, from id: UUID) -> WorkoutDraft {
        changing(id) { draft in
            let sets = draft.exercise.sets
            guard let target = sets.first(where: { $0.setNumber == setNumber }),
                  !target.isCompleted, sets.count > 1 else { return }
            draft.exercise.sets = sets.filter { $0.id != target.id }.enumerated().map { index, kept in
                var renumbered = kept
                renumbered.setNumber = index + 1
                return renumbered
            }
        }
    }

    // Only what a set asks for is changed here. What was done is the session's
    // to write, and a performed set's targets are what it was judged against.
    func retargeting(
        _ setNumber: Int,
        of id: UUID,
        reps: Int? = nil,
        weightKg: Double? = nil,
        seconds: Int? = nil
    ) -> WorkoutDraft {
        changing(id) { draft in
            guard let index = draft.exercise.sets.firstIndex(where: { $0.setNumber == setNumber }),
                  !draft.exercise.sets[index].isCompleted else { return }
            let before = draft.exercise.sets[index].targetReps
            switch draft.exercise.measure {
            case .weightAndReps:
                draft.exercise.sets[index].targetReps = reps
                draft.exercise.sets[index].targetWeightKg = weightKg
            case .reps:
                draft.exercise.sets[index].targetReps = reps
            case .duration:
                draft.exercise.sets[index].targetSeconds = seconds
            }
            if draft.exercise.sets[index].targetReps != before { draft.repsWereTyped = true }
        }
    }

    // The day to store. Everything the editor does not own (when it was
    // finished, whether it was started) is the stored day's and is kept.
    func day(from stored: WorkoutDay?, fallbackTitle: String) -> WorkoutDay {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = trimmed.isEmpty ? fallbackTitle : trimmed
        let edited = exercises.map(\.stored)
        guard var day = stored else {
            return WorkoutDay(
                dayNumber: dayNumber, title: named, duration: 0,
                exerciseCount: edited.count, exercises: edited
            )
        }
        day.title = named
        day.exercises = edited
        return day
    }

    // One of the client's own movements, changed from its page, as this draft
    // should now hold it: under its new name wherever it stands and, where
    // how a set of it is counted changed and nothing of it is logged, with
    // sets made again for the new answer. It keeps its place, its superset
    // and its rest. What a set should ask for comes from the client's
    // history, so the new sets are the caller's to make; nil keeps the old.
    func refreshed(
        from entry: CatalogExercise, rebuilt: (WorkoutExercise) -> WorkoutExercise?
    ) -> WorkoutDraft {
        var draft = self
        draft.exercises = exercises.map { current in
            guard current.exercise.exerciseKey == entry.key else { return current }
            var changed = current
            changed.exercise.name = entry.name
            guard current.exercise.measure != entry.measure, !current.isLocked,
                  var fresh = rebuilt(changed.exercise)
            else { return changed }
            fresh.id = current.exercise.id
            fresh.name = entry.name
            fresh.supersetGroup = current.exercise.supersetGroup
            fresh.restTime = current.exercise.restTime
            fresh.pinnedReps = nil
            return DraftExercise(exercise: fresh)
        }
        return draft
    }

    private func changing(_ id: UUID, _ change: (inout DraftExercise) -> Void) -> WorkoutDraft {
        guard let index = exercises.firstIndex(where: { $0.id == id }) else { return self }
        var draft = self
        change(&draft.exercises[index])
        return draft
    }
}

nonisolated struct DraftExercise: Identifiable, Equatable, Sendable {
    var exercise: WorkoutExercise
    var repsWereTyped = false

    // Every movement has an identity of its own from the moment it is made,
    // stored or not, so the editor needs no second one to tell two apart.
    var id: UUID { exercise.id }

    // A set already logged is a record of something that happened. The
    // movement it belongs to can gain sets but cannot be swapped or removed
    // from under it.
    var isLocked: Bool { exercise.sets.contains(where: \.isCompleted) }

    var stored: WorkoutExercise {
        var stored = exercise
        stored.setCount = exercise.sets.count
        // An exercise is done when its sets are, so one that has just gained a
        // set is not.
        stored.isCompleted = exercise.isCompleted && exercise.sets.allSatisfy(\.isCompleted)
        stored.pinnedReps = pinnedReps
        return stored
    }

    // Reps the client typed are theirs to keep, but only when they asked the
    // same of every set: a pyramid has no one number to come back to.
    private var pinnedReps: Int? {
        guard repsWereTyped else { return exercise.pinnedReps }
        guard exercise.measure != .duration else { return nil }
        let asked = Set(exercise.sets.map(\.targetReps))
        return asked.count == 1 ? asked.first ?? nil : nil
    }
}
