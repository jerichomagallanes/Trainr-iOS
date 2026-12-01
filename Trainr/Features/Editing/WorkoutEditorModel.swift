import Foundation
import Observation

// Which workout the editor was opened on. A workout being built has no stored
// day yet; the slot says where it goes.
nonisolated struct EditTarget: Identifiable, Hashable, Sendable {
    var dayID: UUID?
    var dayNumber: Int

    var id: String { dayID?.uuidString ?? "new-\(dayNumber)" }
}

nonisolated struct WorkoutEditorState: Equatable, Sendable {
    // Nothing is drawn until the read lands: an empty draft would otherwise
    // read as a workout with nothing in it.
    var hasLoaded = false
    // The day is finished, in the past, or gone. There is nothing to edit and
    // the screen leaves rather than show a form that cannot be saved.
    var isUnavailable = false
    var draft = WorkoutDraft(dayNumber: 1)
    var date = Date.distantPast
    var units = UnitSystem.metric
    // What the workout would be called if the client leaves the name empty.
    var focus: [WorkoutFocus] = []
    var minutes = 0
    var hasChanges = false
}

@Observable
final class WorkoutEditorModel {

    private(set) var state = WorkoutEditorState()

    private let dependencies: AppDependencies
    private let target: EditTarget
    private let clock: WallClock
    private let prefill: ExercisePrefill

    private var user: UserProfile?
    private var plan: WeeklyPlan?
    private var stored: WorkoutDay?
    private var original = WorkoutDraft(dayNumber: 1)
    // Read once, and only if a movement is added: every stored week is more
    // than opening the editor to rename a workout should cost.
    private var history: [WeeklyPlan]?

    init(dependencies: AppDependencies, target: EditTarget, clock: WallClock = .system) {
        self.dependencies = dependencies
        self.target = target
        self.clock = clock
        prefill = ExercisePrefill(catalog: dependencies.catalog)
    }

    var ownedEquipment: Set<Equipment> { Set(user?.availableEquipment ?? []) }
    var injuries: [Injury] { user?.injuries ?? [] }
    var userID: UUID? { user?.id }

    func load() {
        let store = dependencies.store
        guard let profile = dependencies.attempt("currentUser", { try store.currentUser() }),
              let newest = dependencies.attempt(
                "newestPlan", { try store.plan(for: profile.id, weekNumber: nil) }
              )
        else {
            state = WorkoutEditorState(hasLoaded: true, isUnavailable: true)
            return
        }
        user = profile

        let day = target.dayID.flatMap { restored($0, in: newest) }
        let slot = day?.dayNumber ?? target.dayNumber
        let date = WorkoutWeek.date(of: slot, startingFrom: newest.weekStartDate())
        let isPast = date < WorkoutWeek.startOfDay(clock.now())
        let slotIsTaken = day == nil && newest.workoutDays.contains { $0.dayNumber == slot }
        let missing = target.dayID != nil && day == nil
        if missing || isPast || slotIsTaken || day?.status == .completed {
            state = WorkoutEditorState(hasLoaded: true, isUnavailable: true)
            return
        }

        plan = newest
        stored = day
        original = day.map { WorkoutDraft($0) } ?? WorkoutDraft(dayNumber: slot)
        // A movement stored before rest could be chosen has none written down.
        // It is shown what the plan budgeted for it, so the row never reads
        // blank and what is saved is what was on screen.
        for index in original.exercises.indices {
            original.exercises[index].exercise.restTime = SessionEstimate.restSeconds(
                original.exercises[index].exercise, user: profile, catalog: dependencies.catalog
            )
        }
        var loaded = described(original)
        loaded.date = date
        loaded.units = profile.weightUnits
        state = loaded
    }

    // Today's adjustment hides sets and stands a substitute in for a movement.
    // Edited as it stands, the plan would be saved with half of it invisible,
    // so the adjustment is put back first and the editor sees the whole day.
    // The plan screen asks before it gets this far; this is the write that
    // makes it true whichever door the editor was opened through.
    private func restored(_ dayID: UUID, in plan: WeeklyPlan) -> WorkoutDay? {
        guard plan.workoutDays.contains(where: { $0.id == dayID }) else { return nil }
        let store = dependencies.store
        if let active = dependencies.attempt(
            "activeAdjustment", { try store.activeAdjustment(dayID: dayID) }
        ) {
            _ = dependencies.adjustments.undo(adjustmentID: active.id, now: clock.now())
        }
        return dependencies.attempt("day", { try store.day(id: dayID) })
    }

    func rename(_ title: String) { edit { $0.renamed(title) } }

    func add(_ exerciseKeys: [String]) {
        guard let user else { return }
        let weeks = allWeeks()
        let now = clock.now()
        edit { draft in
            draft.adding(exerciseKeys.compactMap {
                prefill.exercise(for: $0, user: user, history: weeks, now: now)
            })
        }
    }

    // The replacement keeps how many sets and how long a rest the movement it
    // replaces had, where both are counted in reps. Anything timed takes its
    // own shape instead: a plank's three sets are not three runs.
    func replace(_ id: UUID, with exerciseKey: String) {
        guard let user,
              let replaced = state.draft.exercises.first(where: { $0.id == id })?.exercise,
              let incoming = dependencies.catalog[exerciseKey]
        else { return }
        let sameShape = incoming.measure != .duration && replaced.measure != .duration
        guard let with = prefill.exercise(
            for: exerciseKey, user: user, history: allWeeks(), now: clock.now(),
            sets: sameShape ? replaced.sets.count : nil,
            restSeconds: sameShape ? replaced.restTime : nil
        ) else { return }
        edit { $0.replacing(id, with: with) }
    }

    // One of their own was changed from its page. The workout is about to be
    // saved over what is stored, so it takes the new name, or it would write
    // the old one back. How a set of it is counted can only have changed for
    // one no saved workout has, which here is one this edit has just added:
    // its sets are made again the way adding it would make them, as many as
    // it had. What was loaded takes the new name too, because a rename made
    // on another page is not a change to this workout to ask about on leaving.
    func ownExerciseChanged(_ exerciseKey: String) {
        guard let user, let entry = dependencies.catalog[exerciseKey] else { return }
        original = original.refreshed(from: entry) { _ in nil }
        let weeks = allWeeks()
        let now = clock.now()
        edit { draft in
            draft.refreshed(from: entry) { stale in
                prefill.exercise(
                    for: exerciseKey, user: user, history: weeks, now: now,
                    sets: stale.sets.count, restSeconds: stale.restTime
                )
            }
        }
    }

    func remove(_ id: UUID) { edit { $0.removing(id) } }

    func move(from: Int, to: Int) { edit { $0.moving(from: from, to: to) } }

    func rest(_ id: UUID, seconds: Int) { edit { $0.resting(id, seconds: seconds) } }

    func pair(_ id: UUID, with partner: UUID) { edit { $0.pairing(id, with: partner) } }

    func unpair(_ id: UUID) { edit { $0.unpairing(id) } }

    func addSet(to id: UUID) { edit { $0.addingSet(to: id) } }

    func removeSet(_ setNumber: Int, from id: UUID) { edit { $0.removingSet(setNumber, from: id) } }

    func retarget(_ id: UUID, set: ExerciseSet) {
        edit {
            $0.retargeting(
                set.setNumber, of: id,
                reps: set.targetReps, weightKg: set.targetWeightKg, seconds: set.targetSeconds
            )
        }
    }

    // The name is passed in because it is a string the screen owns: what a
    // workout nobody named is called is a matter of language, not of state.
    // True once the day is written, which is when the screen may leave.
    func save(fallbackTitle: String) -> Bool {
        guard let user, let plan, state.draft.canBeSaved else { return false }
        let day = state.draft.day(from: stored, fallbackTitle: fallbackTitle)
            .described(for: user, catalog: dependencies.catalog)
        let store = dependencies.store
        let now = clock.now()
        return dependencies.attempt("saveEditedDay", {
            try store.saveEditedDay(day, planID: plan.id, editedAt: now)
            return true
        }) ?? false
    }

    private func allWeeks() -> [WeeklyPlan] {
        if let history { return history }
        let store = dependencies.store
        let weeks = user.flatMap { owner in
            dependencies.attempt("plans", { try store.plans(for: owner.id) })
        } ?? []
        history = weeks
        return weeks
    }

    private func edit(_ change: (WorkoutDraft) -> WorkoutDraft) {
        guard state.hasLoaded, !state.isUnavailable else { return }
        var next = described(change(state.draft))
        next.date = state.date
        next.units = state.units
        state = next
    }

    private func described(_ draft: WorkoutDraft) -> WorkoutEditorState {
        let day = draft.day(from: stored, fallbackTitle: "")
        return WorkoutEditorState(
            hasLoaded: true,
            draft: draft,
            focus: WorkoutFocus.of(day.exercises, catalog: dependencies.catalog),
            minutes: user.map { day.described(for: $0, catalog: dependencies.catalog).duration } ?? 0,
            // What was changed is what would be saved: a movement swapped and
            // swapped back, or a set added and taken away, is no change.
            hasChanges: draft.title != original.title
                || draft.exercises.map(\.exercise) != original.exercises.map(\.exercise)
        )
    }
}
