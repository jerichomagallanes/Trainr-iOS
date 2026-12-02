import Foundation
import Observation

// One session is one model: what a set can do, the rest between sets and what
// is written when. Split across files it would have to open its state to all of
// them, which is worse than a long file.

@Observable
final class RoutineDetailModel {

    private(set) var state = RoutineDetailState()
    // Raised by a save and cleared by the view that acts on it, never rebuilt
    // from what is stored: a screen restored later must not navigate again.
    private(set) var pendingSavedEvent: SessionSavedEvent?

    private let dependencies: AppDependencies
    private let requestedDayNumber: Int
    // A day opened from an earlier week must load that week's routine, not the
    // same weekday of the newest one.
    private let requestedWeekNumber: Int?
    private let wallClock: WallClock

    // The end of a rest is the only thing the screen has to announce, and a
    // screen that was away for it has nothing to catch up on, so it is dropped
    // rather than kept until somebody asks.
    @ObservationIgnored var onRestFinished: (() -> Void)?

    private let restClock: RestClock
    // Whether the workout is the screen being looked at, apart from whether
    // the app is: only then is the app coming and going any of its business.
    @ObservationIgnored private var isOnScreen = false
    // Nil when the routine came from no stored day, so nothing persists rows
    // that do not exist.
    private var storedDay: WorkoutDay?

    init(
        dependencies: AppDependencies, dayNumber: Int, weekNumber: Int? = nil,
        wallClock: WallClock = .system
    ) {
        self.dependencies = dependencies
        self.requestedDayNumber = dayNumber
        self.requestedWeekNumber = weekNumber.flatMap { $0 > 0 ? $0 : nil }
        self.wallClock = wallClock
        self.restClock = RestClock(alerts: dependencies.timerAlerts)
        state.dayNumber = dayNumber
        restClock.onChange = { [weak self] in self?.state.rest = $0 }
        restClock.onFinished = { [weak self] in self?.onRestFinished?() }
    }

    // Re-reads the stored day without losing what the screen is doing: the
    // rest, the open exercise page and the scroll request all survive. The date is
    // read again with it, so a screen left open past the end of its week stops
    // being writable rather than keeping the answer it loaded with.
    func load() {
        let store = dependencies.store
        guard let profile = dependencies.attempt("currentUser", { try store.currentUser() }) else {
            state.isLoaded = true
            return
        }
        state.unitSystem = profile.weightUnits
        let week = dependencies.attempt("weekOutline", {
            try store.weekOutline(userID: profile.id, weekNumber: requestedWeekNumber)
        })
        let index = week?.days.firstIndex { $0.dayNumber == requestedDayNumber }
        guard let week, let index,
              let day = dependencies.attempt("day", { try store.day(id: week.days[index].id) })
        else {
            state.isLoaded = true
            return
        }
        storedDay = day
        // History stops at this day's own completion, so a finished day still
        // shows what "previous" meant at the time.
        let before = day.completedAt ?? .distantFuture
        let previousByKey = dependencies.attempt("previousSets", {
            try store.previousSets(
                userID: profile.id,
                exerciseKeys: day.exercises.map(\.exerciseKey),
                excludingDayID: day.id,
                before: before
            )
        }) ?? [:]
        let adjustment = dependencies.attempt("activeAdjustment", {
            try store.activeAdjustment(dayID: day.id)
        })

        state.routine = day.toRoutineUi(
            previousByKey: previousByKey, catalog: dependencies.catalog, injuries: profile.injuries,
            user: profile
        )
        let weekStart = week.weekStartDate()
        state.isReadOnly = WorkoutWeek.hasEnded(weekStartingAt: weekStart, now: wallClock.now())
        refreshSession()
        // "Day 2", not day 3: the design counts workout days, not weekdays.
        state.dayNumber = index + 1
        state.weekNumber = week.weekNumber
        state.completesTheWeek = Self.completesTheWeek(week.days.map(\.countsAsCompleted), dayNumber: index + 1)
        state.outcome = dependencies.attempt("outcome", { try store.outcome(dayID: day.id) })
        state.activeAdjustment = adjustment
        state.adjustedBanner = adjustment.map {
            AdjustedBannerUi($0.proposal, day: day, catalog: dependencies.catalog)
        }
        // The note belongs to one undo, not to whatever the day shows next.
        state.undoKeptSets = nil
        // A rest outlives a reload, but not the movement it followed.
        if let rest = state.rest,
           !state.routine.exercises.contains(where: { $0.exerciseID == rest.exerciseID }) {
            restClock.cancel()
        }
        // An exercise page outlives a reload only while its movement is still
        // in the day: an adjustment can take it out.
        if let key = state.detailKey, !state.routine.exercises.contains(where: { $0.exerciseKey == key }) {
            state.detailKey = nil
        }
        state.isLoaded = true
    }

    // MARK: - Adjusting

    func openAdjustSheet() {
        guard !state.isReadOnly else { return }
        state.isShowingAdjustSheet = true
        state.isPickingExercise = false
    }

    // A note asking how a movement is done has already answered the sheet's
    // first question, so it opens on the exercises.
    func openExercisePicker() {
        guard !state.isReadOnly else { return }
        state.isShowingAdjustSheet = true
        state.isPickingExercise = true
    }

    func dismissAdjustSheet() {
        state.isShowingAdjustSheet = false
        state.isPickingExercise = false
    }

    // "Show me how" is the exercise's own page: its how-to, its video and what
    // was done with it before. Tapping the name opens the same page.
    func showHowTo(at position: Int) {
        guard let exercise = state.routine.exercises.first(where: { $0.position == position }),
              !exercise.exerciseKey.isEmpty
        else { return }
        showHowTo(key: exercise.exerciseKey)
    }

    // The key, not the position: a replaced exercise is a new row whose place
    // in the day only the stored plan knows.
    func showHowTo(key: String) {
        guard state.routine.exercises.contains(where: { $0.exerciseKey == key }) else { return }
        state.isShowingAdjustSheet = false
        state.isPickingExercise = false
        state.detailKey = key
    }

    func dismissDetail() {
        state.detailKey = nil
    }

    func scrolled() {
        state.scrollToPosition = nil
    }

    // Returns the undone cycle so the caller can hand its allowance back.
    @discardableResult
    func undoAdjustment() -> String? {
        guard !state.isReadOnly, let adjustment = state.activeAdjustment else { return nil }
        let result = dependencies.adjustments.undo(adjustmentID: adjustment.id, now: Date())
        load()
        guard case let .restored(_, kept) = result else { return nil }
        reopen()
        state.undoKeptSets = kept > 0 ? kept : nil
        return adjustment.proposal.proposalID
    }

    // MARK: - Editing

    func update(_ set: ExerciseSet, at position: Int) {
        guard !state.isReadOnly else { return }
        let was = completion(at: position)
        let wasTicked = isTicked(setNumber: set.setNumber, at: position)
        if set.isCompleted != wasTicked { reopen() }
        state.routine = state.routine.updating(set, at: position)
        reconcileCompletion(at: position, was: was)
        if set.isCompleted, wasTicked == false {
            beginSession()
            follow(
                state.routine.afterTicking(set.setNumber, at: position),
                setNumber: set.setNumber, at: position
            )
        } else if !set.isCompleted, wasTicked == true {
            restClock.takeBack(exerciseID: exerciseID(at: position), setNumber: set.setNumber)
            endSessionIfNothingIsDone()
        }

        // The state holds the origin-stamped copy; the row handed in knows only
        // the numbers.
        guard storedExercise(at: position) != nil,
              let stamped = state.routine.exercises.first(where: { $0.position == position })?
                  .sets.first(where: { $0.setNumber == set.setNumber })
        else { return }
        dependencies.attempt("updateSet", { try dependencies.store.updateSet(stamped) })
    }

    func addSet(at position: Int) {
        guard !state.isReadOnly else { return }
        reopen()
        let was = completion(at: position)
        state.routine = state.routine.addingSet(at: position)
        reconcileCompletion(at: position, was: was)

        guard let exercise = storedExercise(at: position),
              let added = state.routine.exercises.first(where: { $0.position == position })?.sets.last
        else { return }
        dependencies.attempt("addSet", { try dependencies.store.addSet(added, exerciseID: exercise.id) })
    }

    func deleteSet(numbered setNumber: Int, at position: Int) {
        guard !state.isReadOnly,
              let sets = state.routine.exercises.first(where: { $0.position == position })?.sets,
              let set = sets.first(where: { $0.setNumber == setNumber })
        else { return }

        reopen()
        let was = completion(at: position)
        state.routine = state.routine.removingSet(numbered: setNumber, at: position)
        reconcileCompletion(at: position, was: was)

        guard storedExercise(at: position) != nil else { return }
        dependencies.attempt("deleteSet", { try dependencies.store.deleteSet(id: set.id) })
        // The renumbered rows are written back, so order survives a reload.
        for kept in state.routine.exercises.first(where: { $0.position == position })?.sets ?? [] {
            dependencies.attempt("updateSet", { try dependencies.store.updateSet(kept) })
        }
    }

    func completeRoutine() {
        guard !state.isReadOnly else { return }
        restClock.cancel()
        beginSession()
        state.routine = state.routine.completingAll()
        persistEveryExercise(completed: true)
        reopen()

        guard let day = storedDay else { return }
        let planned = state.routine.plannedSetCount
        // Stamped now rather than from the day: completedAt is kept from the
        // first time the day closed, which can be well before this finish.
        let outcome = SessionOutcome(
            dayID: day.id, finishKind: .full, finishedAt: wallClock.now(),
            performedSetCount: planned, plannedSetCount: planned
        )
        if saved(outcome) { state.outcome = outcome }
    }

    // MARK: - Finishing early

    // The save failed and the person was told; the next Finish asks again.
    func dismissSaveFailure() {
        state.saveFailed = false
    }

    // Saves what was logged and nothing more: no set is filled and no exercise
    // is ticked, so the record reads back as the work actually done.
    func finishEarly() {
        // A burst of taps saves once: the event stands until the view has left.
        guard !state.isReadOnly, pendingSavedEvent == nil else { return }
        restClock.cancel()
        guard let day = storedDay else { return }

        let now = wallClock.now()
        var finished = day
        finished.status = .completed
        finished.completedAt = day.completedAt ?? now

        let sets = state.routine.exercises.flatMap(\.sets)
        let outcome = SessionOutcome(
            dayID: day.id,
            finishKind: .partial,
            finishedAt: now,
            performedSetCount: sets.count(where: \.isCompleted),
            plannedSetCount: sets.count(where: { $0.omittedBy == nil })
        )

        let wroteDay = dependencies.attempt("updateDay", {
            try dependencies.store.updateDay(finished)
        }) != nil
        guard wroteDay, saved(outcome) else {
            // Two writes, no transaction: the day goes back, or the plan shows
            // a completed chip for a session that was never saved.
            dependencies.attempt("updateDay", { try dependencies.store.updateDay(day) })
            state.saveFailed = true
            return
        }

        storedDay = finished
        refreshSession()
        state.outcome = outcome
        state.saveFailed = false
        pendingSavedEvent = SessionSavedEvent(
            dayNumber: state.dayNumber,
            weekNumber: state.weekNumber,
            performedExercises: state.routine.performedExerciseCount,
            plannedExercises: state.routine.plannedExerciseCount
        )
    }

    func consumeSavedEvent() {
        pendingSavedEvent = nil
    }

    private func saved(_ outcome: SessionOutcome) -> Bool {
        dependencies.attempt("saveOutcome", { try dependencies.store.saveOutcome(outcome) }) != nil
    }

    // The day's status follows from its exercises, so persistDayStatus moves it
    // back out of completed without being told to.
    func clearProgress() {
        guard !state.isReadOnly else { return }
        reopen(anyOutcome: true)
        restClock.cancel()
        state.routine = state.routine.clearingProgress()
        // Starting over is not having started: the session clock goes with the ticks.
        storedDay?.startedAt = nil
        persistEveryExercise(completed: false)
        guard let day = storedDay,
              dependencies.adjustments.withdrawUndoneSubstitutes(dayID: day.id) > 0
        else { return }
        load()
    }

    // MARK: - Rest

    private func follow(_ next: RoutineUi.AfterSet, setNumber: Int, at position: Int) {
        restClock.cancel()
        switch next {
        case .rest(let seconds):
            restClock.start(.started(
                exerciseID: exerciseID(at: position), setNumber: setNumber,
                seconds: seconds, from: Date()
            ))
        case .movement(let position):
            state.scrollToPosition = position
        case .nothing:
            break
        }
    }

    func skipRest() { restClock.cancel() }

    func extendRest() { restClock.extend(by: Self.restStepSeconds) }

    func shortenRest() { restClock.shorten(by: Self.restStepSeconds) }

    // The rest after this movement's sets, changed on the workout itself. It
    // is the stored rest the editor changes too, so the plan's minutes and the
    // next tick both follow it. A rest already counting keeps its own length.
    func setRest(_ seconds: Int, at position: Int) {
        guard !state.isReadOnly, var day = storedDay, let index = storedIndex(at: position),
              var exercise = storedExercise(at: position)
        else { return }
        let rest = max(seconds, 0)
        exercise.restTime = rest
        day.exercises[index] = exercise
        storedDay = day
        state.routine.exercises = state.routine.exercises.map { shown in
            guard shown.position == position else { return shown }
            var changed = shown
            changed.restSeconds = rest
            return changed
        }
        dependencies.attempt("updateExercise", { try dependencies.store.updateExercise(exercise) })
    }

    func restTick(at now: Date) -> Bool { restClock.tick(at: now) }

    static let restStepSeconds = 15

    // Finishing the last outstanding day ends the week, not just the day.
    static func completesTheWeek(_ counted: [Bool], dayNumber: Int) -> Bool {
        counted.enumerated()
            .filter { index, _ in index != dayNumber - 1 }
            .allSatisfy { _, countsAsCompleted in countsAsCompleted }
    }
}

// MARK: - Leaving and coming back

extension RoutineDetailModel {

    // The model outlives the view, held as @State until SwiftUI drops the
    // destination, so without this the rest keeps counting for a screen nobody
    // is looking at. Its alert goes with the screen too: a rest with no screen
    // to come back to has nothing to announce.
    func screenWentAway() {
        isOnScreen = false
        restClock.pause()
        onRestFinished = nil
    }

    // The rest is held as an end time, so coming back reads the clock rather
    // than carrying on from the second the screen left on: one that ran out
    // while away is simply over. The handler is restored after that catch-up,
    // so an end nobody could see is not played back as an alarm.
    func screenCameBack(restOver: @escaping () -> Void = {}) {
        isOnScreen = true
        restClock.resume()
        onRestFinished = restOver
    }

    // The app left the front with this screen on it: the phone was locked, or
    // another app opened. Counting stops, as it does when the screen goes, but
    // the lock screen keeps what it was given. Saying the end from there is
    // the whole point, and the screen says nothing about an end it was not in
    // front for.
    func appWentAway() {
        guard isOnScreen else { return }
        restClock.suspend()
        onRestFinished = nil
    }

    // And came back: a rest that ran out in between is over, in silence, and
    // one still running carries on counting.
    func appCameBack(restOver: @escaping () -> Void = {}) {
        guard isOnScreen else { return }
        screenCameBack(restOver: restOver)
    }
}

// MARK: - Persistence

private extension RoutineDetailModel {

    func exerciseID(at position: Int) -> UUID? {
        state.routine.exercises.first { $0.position == position }?.exerciseID
    }

    func completion(at position: Int) -> Bool? {
        state.routine.exercises.first { $0.position == position }?.isCompleted
    }

    func isTicked(setNumber: Int, at position: Int) -> Bool? {
        state.routine.exercises.first { $0.position == position }?
            .sets.first { $0.setNumber == setNumber }?.isCompleted
    }

    // New work on a day finished early opens it again: the partial outcome goes,
    // and the status follows the sets until the day is finished once more. A
    // corrected number is not new work, so it leaves the day closed; starting
    // over is, and takes a full outcome with it.
    func reopen(anyOutcome: Bool = false) {
        guard let kind = state.outcome?.finishKind, anyOutcome || kind == .partial, let day = storedDay,
              dependencies.attempt("deleteOutcome", { try dependencies.store.deleteOutcome(dayID: day.id) }) != nil
        else { return }
        state.outcome = nil
        storedDay?.completedAt = nil
        persistDayStatus()
    }

    // The screen shows the change the moment it happens, so the record follows
    // at once.
    func reconcileCompletion(at position: Int, was: Bool?) {
        guard let now = completion(at: position), now != was else { return }
        persistExercise(at: position, completed: now)
    }

    // A card's position counts the exercises still in today's session; the
    // stored day also holds the ones an adjustment omitted, so the two lists
    // index differently and only the visible one may be counted from.
    func storedIndex(at position: Int) -> Int? {
        guard let day = storedDay, day.visibleExercises.indices.contains(position - 1)
        else { return nil }
        let target = day.visibleExercises[position - 1]
        return day.exercises.firstIndex { $0.id == target.id }
    }

    func storedExercise(at position: Int) -> WorkoutExercise? {
        guard let day = storedDay, let index = storedIndex(at: position) else { return nil }
        return day.exercises[index]
    }

    func persistExercise(at position: Int, completed: Bool) {
        guard var day = storedDay, let index = storedIndex(at: position),
              var exercise = storedExercise(at: position)
        else { return }
        exercise.isCompleted = completed
        day.exercises[index] = exercise
        storedDay = day

        dependencies.attempt("updateExercise", { try dependencies.store.updateExercise(exercise) })
        // Un-ticking clears the sets' marks too, and those reach the record.
        persistFilledSets(at: [position])
        persistDayStatus()
    }

    // Completing leaves what an adjustment omitted alone; clearing does not, so
    // undoing the adjustment hands the exercise back unticked.
    func persistEveryExercise(completed: Bool) {
        guard var day = storedDay else { return }
        day.exercises = day.exercises.map { exercise in
            guard !(completed && exercise.isOmittedToday) else { return exercise }
            var marked = exercise
            marked.isCompleted = completed
            return marked
        }
        storedDay = day

        for exercise in completed ? day.visibleExercises : day.exercises {
            dependencies.attempt("updateExercise", { try dependencies.store.updateExercise(exercise) })
        }
        persistFilledSets(at: state.routine.exercises.map(\.position))
        persistDayStatus()
    }

    // Stored the way it will be read back: by the PREVIOUS column, and by the
    // progression that builds next week.
    func persistFilledSets(at positions: [Int]) {
        guard var day = storedDay else { return }
        for position in positions {
            guard let index = storedIndex(at: position) else { continue }
            let stored = day.exercises[index]
            let logged = state.routine.exercises
                .first { $0.position == position }?.sets ?? []
            let before = Dictionary(uniqueKeysWithValues: stored.sets.map { ($0.id, $0) })

            for set in logged where before[set.id] != set {
                dependencies.attempt("updateSet", { try dependencies.store.updateSet(set) })
            }
            // The omitted rows are not on screen and must survive: undo puts
            // them back.
            day.exercises[index].sets = (stored.sets.filter { $0.omittedBy != nil } + logged)
                .sorted { $0.setNumber < $1.setNumber }
        }
        storedDay = day
    }

    func persistDayStatus() {
        guard state.outcome?.finishKind != .partial, var day = storedDay else { return }
        let visible = day.visibleExercises
        let status = WorkoutStatus.derived(performed: visible.count(where: \.isCompleted), of: visible.count)

        day.status = status
        day.completedAt = status == .completed ? (day.completedAt ?? wallClock.now()) : nil
        storedDay = day
        dependencies.attempt("updateDay", { try dependencies.store.updateDay(day) })
        refreshSession()
    }

    // MARK: - The session clock

    // The clock starts with the first thing done and is not restarted by the
    // second. A start left standing from long ago is the exception: that
    // session is over, and what is done now begins another.
    func beginSession() {
        guard var day = storedDay else { return }
        let now = wallClock.now()
        if let standing = day.startedAt,
           (0..<SessionClockUi.staleAfter).contains(now.timeIntervalSince(standing)) {
            return
        }
        day.startedAt = now
        storedDay = day
        dependencies.attempt("setSessionStart", {
            try dependencies.store.setSessionStart(now, dayID: day.id)
        })
        refreshSession()
    }

    // Taking back the only thing done is not having started.
    func endSessionIfNothingIsDone() {
        guard var day = storedDay, day.startedAt != nil else { return }
        let somethingIsDone = state.routine.exercises.contains { exercise in
            exercise.isCompleted || exercise.sets.contains(where: \.isCompleted)
        }
        guard !somethingIsDone else { return }
        day.startedAt = nil
        storedDay = day
        dependencies.attempt("setSessionStart", {
            try dependencies.store.setSessionStart(nil, dayID: day.id)
        })
        refreshSession()
    }

    // A record keeps the time it took. Only a day still open is being timed.
    func refreshSession() {
        guard let day = storedDay, let startedAt = day.startedAt,
              day.completedAt != nil || !state.isReadOnly
        else {
            state.session = nil
            return
        }
        state.session = SessionClockUi(startedAt: startedAt, endedAt: day.completedAt)
    }
}
