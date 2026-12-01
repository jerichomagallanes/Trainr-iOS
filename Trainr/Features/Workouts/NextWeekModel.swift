import Foundation
import Observation

@Observable
final class NextWeekModel {

    private(set) var failure: PlanGenerationResult?
    // Counts up so a repeated failure still registers as a new one.
    private(set) var failureCount = 0
    // State rather than a callback: a screen rebuilt mid-generation would never
    // hear a callback made by the one it replaced.
    private(set) var isReady = false
    // Ready says the screen may leave; this says a week was written. They are
    // not the same: a run that found the week already there is ready and has
    // nothing to charge for.
    private(set) var wroteAWeek = false

    private let dependencies: AppDependencies
    private let charge: () -> Void
    // Without this a second ask runs alongside the first and both write a week.
    private var isWorking = false
    // The request runs to completion either way, having no cancellation point
    // of its own; cancelling only stops the week being written.
    private var run: Task<Void, Never>?

    init(dependencies: AppDependencies, charge: @escaping () -> Void = {}) {
        self.dependencies = dependencies
        self.charge = charge
    }

    // The finished week seeds the request, so the next week progresses from
    // what was lifted rather than the intake answers.
    func generateNextWeek() {
        guard !isWorking else { return }
        isWorking = true
        beginRun()

        run = Task { [weak self] in
            defer { self?.isWorking = false }
            await self?.generate()
        }
    }

    // The same sessions and loads with every log cleared. The copy joins the
    // plan at the end and takes its dates from there, so repeating an old week
    // never reaches into weeks already trained.
    func repeatWeek(numbered sourceWeekNumber: Int? = nil) {
        guard !isWorking else { return }
        isWorking = true
        beginRun()
        defer { isWorking = false }

        guard let (_, plans) = nextWeekSource(), let latest = plans.first else { return }

        let source = sourceWeekNumber
            .flatMap { number in plans.first { $0.weekNumber == number } } ?? latest
        let copy = Self.repeated(source, weekNumber: latest.weekNumber + 1, startingOn: startAfter(latest))
        // Ready means a week was written, so it cannot be announced from a
        // defer: the guard above can turn the copy down.
        wroteAWeek = wrote(copy, charging: false)
        guard wroteAWeek else { return }
        isReady = true
    }

    // An empty week for the client to fill, after the one that is over or as
    // the first when there is none. Nothing is written for them, so nothing is
    // charged: this is the way on that asks for no allowance at all.
    func startOwnWeek() {
        guard !isWorking else { return }
        isWorking = true
        beginRun()
        defer { isWorking = false }

        let store = dependencies.store
        guard let user = dependencies.attempt("currentUser", { try store.currentUser() }),
              let plans = dependencies.attempt("plans", { try store.plans(for: user.id) })
        else { return }
        let latest = plans.max(by: { $0.weekNumber < $1.weekNumber })
        if let latest, !latest.isReadyForTheNextWeek() { return }
        let number = (latest?.weekNumber ?? 0) + 1
        guard dependencies.attempt("plan", { try store.plan(for: user.id, weekNumber: number) }) == nil
        else { return }

        wroteAWeek = wrote(
            .own(
                userID: user.id, weekNumber: number,
                startingOn: latest.map(startAfter) ?? WorkoutWeek.startOfDay(),
                title: latest?.title.withoutWeekNumber ?? WeeklyPlan.ownWeekTitle
            ),
            charging: false
        )
        guard wroteAWeek else { return }
        isReady = true
    }

    // Replaces the week you are in rather than adding one after it: the number
    // and the dates stay. The old week goes only once a replacement exists.
    func regenerateThisWeek() {
        guard !isWorking else { return }
        isWorking = true
        beginRun()

        run = Task { [weak self] in
            defer { self?.isWorking = false }
            await self?.regenerate()
        }
    }

    // The model outlives any one generation, so without this a second visit
    // reports a week ready before it has asked for one.
    private func beginRun() {
        failure = nil
        isReady = false
        wroteAWeek = false
    }

    func cancelRun() {
        run?.cancel()
        run = nil
    }

    private func generate() async {
        // Nothing to build on, or the week is already there: either way, ready.
        guard let (user, plans) = nextWeekSource(), let latest = plans.first else {
            isReady = true
            return
        }
        let result = await dependencies.planGenerator.generate(
            PlanRequest(
                user: user,
                weekNumber: latest.weekNumber + 1,
                startDate: startAfter(latest),
                history: plans
            )
        )

        guard !Task.isCancelled else { return }
        guard case .generated(let plan) = result else {
            failure = result
            failureCount += 1
            return
        }
        wroteAWeek = wrote(plan)
        isReady = true
    }

    private func regenerate() async {
        guard let user = dependencies.attempt("currentUser", { try dependencies.store.currentUser() }),
              let plans = dependencies.attempt("plans", { try dependencies.store.plans(for: user.id) }),
              let current = plans.max(by: { $0.weekNumber < $1.weekNumber }),
              !current.isReadyForTheNextWeek()
        else {
            isReady = true
            return
        }

        let result = await dependencies.planGenerator.generate(
            PlanRequest(
                user: user,
                weekNumber: current.weekNumber,
                startDate: current.weekStartDate(),
                // The weeks before this one, so a replacement still progresses
                // from what was lifted.
                history: plans.filter { $0.weekNumber < current.weekNumber }
                    .sorted { $0.weekNumber > $1.weekNumber },
                // New movements are the point of asking again.
                freshCast: true
            )
        )

        guard !Task.isCancelled else { return }
        guard case .generated(let plan) = result else {
            failure = result
            failureCount += 1
            return
        }
        // One save, not a delete and a save: saving replaces the week carrying
        // this number, and there is no transaction to put the two inside, so a
        // write that fails after a delete would take the week and its logs with it.
        wroteAWeek = wrote(plan)
        isReady = true
    }

    // Charged where the week lands rather than on the screen that asked for it:
    // the screen's own wait outlives the save, and the process can end inside it.
    // A copy passes charging: false — it carries the same movements and targets
    // with nothing progressed, so there is nothing new to charge for.
    private func wrote(_ plan: WeeklyPlan, charging: Bool = true) -> Bool {
        guard dependencies.attempt("savePlan", { try dependencies.store.savePlan(plan) }) != nil
        else { return false }
        if charging { charge() }
        return true
    }

    // Nothing when the next week already exists, so revisiting the completion
    // screen cannot stack duplicates.
    // Every stored week, newest first, so the next one can progress from more
    // than the last.
    private func nextWeekSource() -> (UserProfile, [WeeklyPlan])? {
        guard let user = dependencies.attempt("currentUser", { try dependencies.store.currentUser() }),
              let plans = dependencies.attempt("plans", { try dependencies.store.plans(for: user.id) }),
              let latest = plans.max(by: { $0.weekNumber < $1.weekNumber }),
              latest.isReadyForTheNextWeek(),
              dependencies.attempt("plan", {
                  try dependencies.store.plan(for: user.id, weekNumber: latest.weekNumber + 1)
              }) == nil
        else { return nil }
        return (user, plans.sorted { $0.weekNumber > $1.weekNumber })
    }

    // Never overlapping the week it follows, and never starting in the past.
    private func startAfter(_ previous: WeeklyPlan) -> Date {
        let today = WorkoutWeek.startOfDay()
        return max(
            WorkoutWeek.date(
                of: Constants.Workout.daysPerWeek + 1, startingFrom: previous.weekStartDate()
            ),
            today
        )
    }

    static func repeated(
        _ previous: WeeklyPlan, weekNumber: Int, startingOn startDate: Date
    ) -> WeeklyPlan {
        let now = Date()
        var copy = previous
        copy.id = UUID()
        copy.weekNumber = weekNumber
        // Plans stored before titles were cleaned still carry a number.
        copy.title = previous.title.withoutWeekNumber
        copy.startDate = startDate
        copy.createdAt = now
        copy.updatedAt = now
        copy.workoutDays = previous.workoutDays.map { day in
            var fresh = day
            fresh.id = UUID()
            fresh.status = .notStarted
            fresh.completedAt = nil
            fresh.startedAt = nil
            // A substitute and an omission were today's answer to today, and
            // next week is not today.
            fresh.exercises = day.exercises.filter { $0.addedBy == nil }.map { exercise in
                var blank = exercise
                blank.id = UUID()
                blank.isCompleted = false
                blank.sets = exercise.sets.map { set in
                    var cleared = set
                    cleared.id = UUID()
                    cleared.actualReps = nil
                    cleared.actualWeightKg = nil
                    cleared.actualSeconds = nil
                    cleared.isCompleted = false
                    cleared.actualOrigin = .none
                    cleared.omittedBy = nil
                    return cleared
                }
                return blank
            }
            return fresh
        }
        return copy
    }
}
