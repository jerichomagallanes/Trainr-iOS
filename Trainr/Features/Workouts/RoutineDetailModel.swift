import Foundation
import Observation

// One session is one model: what a set can do, the two countdowns and what is
// written when. Split across files it would have to open its state to all of
// them, which is worse than a long file.
// swiftlint:disable file_length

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

    // The end of a countdown is the only thing the screen has to announce, and a
    // screen that was away for it has nothing to catch up on, so it is dropped
    // rather than kept until somebody asks.
    @ObservationIgnored var onTimerFinished: (() -> Void)?
    @ObservationIgnored var onRestFinished: (() -> Void)?

    private var ticker: Task<Void, Never>?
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
    // timer, the open tutorial and the scroll request all survive. The date is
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
        state.equipment = day.derivedEquipment(dependencies.catalog)
        state.totalMinutes = day.remainingMinutes(profile, dependencies.catalog)
        let weekStart = week.weekStartDate()
        state.date = WorkoutWeek.date(of: day.dayNumber, startingFrom: weekStart)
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
        dropTimerIfReplaced()
        // A rest outlives a reload, but not the movement it followed.
        if let rest = state.rest,
           !state.routine.exercises.contains(where: { $0.exerciseID == rest.exerciseID }) {
            restClock.cancel()
        }
        dropTutorialsIfReplaced()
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

    // "Show me how" is the existing tutorial on the card, not a new screen.
    func showHowTo(at position: Int) {
        guard let exercise = state.routine.exercises.first(where: { $0.position == position })
        else { return }
        state.isShowingAdjustSheet = false
        state.isPickingExercise = false
        let opened = ExpandedTutorialUi(position: position, exerciseID: exercise.exerciseID)
        if exercise.steps.isEmpty {
            state.expandedVideo = opened
        } else {
            state.expandedHowTo = opened
        }
        state.scrollToPosition = position
    }

    // The key, not the position: a replaced exercise is a new row whose place
    // in the day only the stored plan knows.
    func showHowTo(key: String) {
        guard let index = storedDay?.visibleExercises.firstIndex(where: { $0.exerciseKey == key })
        else { return }
        showHowTo(at: index + 1)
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

    func toggleExercise(at position: Int) {
        guard !state.isReadOnly else { return }
        reopen()
        let routine = state.routine.toggleCompleted(at: position)
        let nowCompleted = routine.exercises.contains { $0.position == position && $0.isCompleted }

        state.routine = routine
        if nowCompleted {
            clearTimer(at: position)
            beginSession()
        } else {
            endSessionIfNothingIsDone()
        }
        persistExercise(at: position, completed: nowCompleted)
    }

    func update(_ set: ExerciseSet, at position: Int) {
        guard !state.isReadOnly else { return }
        let was = completion(at: position)
        let wasTicked = isTicked(setNumber: set.setNumber, at: position)
        if set.isCompleted != wasTicked { reopen() }
        let set = set.isCompleted && wasTicked == false ? withTheTimeItWasHeldFor(set, at: position) : set
        state.routine = state.routine.updating(set, at: position)
        reconcileCompletion(at: position, was: was)
        if set.isCompleted, wasTicked == false {
            // Ticking the set being held is the end of the hold.
            clearTimer(at: position, holding: set.setNumber)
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
        cancelTick()
        restClock.cancel()
        beginSession()
        state.routine = state.routine.completingAll()
        state.timer = nil
        persistEveryExercise(completed: true)
        reopen()

        guard let day = storedDay else { return }
        let planned = plannedSetCount()
        // Stamped now rather than from the day: completedAt is kept from the
        // first time the day closed, which can be well before this finish.
        let outcome = SessionOutcome(
            dayID: day.id, finishKind: .full, finishedAt: wallClock.now(),
            performedSetCount: planned, plannedSetCount: planned
        )
        if saved(outcome) { state.outcome = outcome }
    }

    // MARK: - Finishing early

    func askToFinishEarly() {
        guard !state.isReadOnly else { return }
        state.isConfirmingFinishEarly = true
        state.saveFailed = false
    }

    func keepTraining() {
        state.isConfirmingFinishEarly = false
        state.saveFailed = false
    }

    func retryFinishEarly() { finishEarly() }

    // Saves what was logged and nothing more: no set is filled and no exercise
    // is ticked, so the record reads back as the work actually done.
    func finishEarly() {
        // A burst of taps saves once: the event stands until the view has left.
        guard !state.isReadOnly, pendingSavedEvent == nil else { return }
        cancelTick()
        restClock.cancel()
        state.timer = nil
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
        state.isConfirmingFinishEarly = false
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

    private func plannedSetCount() -> Int {
        state.routine.exercises.flatMap(\.sets).count(where: { $0.omittedBy == nil })
    }

    // The day's status follows from its exercises, so persistDayStatus moves it
    // back out of completed without being told to.
    func clearProgress() {
        guard !state.isReadOnly else { return }
        reopen(anyOutcome: true)
        cancelTick()
        restClock.cancel()
        state.routine = state.routine.clearingProgress()
        state.timer = nil
        // Starting over is not having started: the session clock goes with the ticks.
        storedDay?.startedAt = nil
        persistEveryExercise(completed: false)
        guard let day = storedDay,
              dependencies.adjustments.withdrawUndoneSubstitutes(dayID: day.id) > 0
        else { return }
        load()
    }

    func toggleVideo(at position: Int) {
        state.expandedVideo = .toggling(state.expandedVideo, at: position, among: state.routine.exercises)
    }

    // Kept apart from the video: collapsing the section should not also lose
    // the player someone left open inside it.
    func toggleHowTo(at position: Int) {
        state.expandedHowTo = .toggling(state.expandedHowTo, at: position, among: state.routine.exercises)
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

    func restTick(at now: Date) -> Bool { restClock.tick(at: now) }

    static let restStepSeconds = 15

    // MARK: - Timer

    // A timer times one hold: the next set of a movement measured in time. A
    // set that says how long is counted down for as long as it asks; one that
    // does not is counted up until it is stopped, and what it was held for is
    // what gets logged. A movement counted in reps has nothing to time. The
    // pause between its sets is the rest's to count, and a second clock
    // running over the same minutes would only be one more thing to read.
    func startTimer(for exercise: ExerciseUi) {
        guard !state.isReadOnly, let hold = exercise.measuredSet else { return }
        cancelTick()
        // Starting a movement's own countdown is starting the movement, and
        // the rest before it is over.
        restClock.cancel()
        beginSession()
        if let seconds = hold.targetSeconds, seconds > 0 {
            state.timer = .running(
                position: exercise.position, exerciseID: exercise.exerciseID,
                setNumber: hold.setNumber, totalSeconds: seconds, from: Date()
            )
        } else {
            state.timer = .countingUp(
                position: exercise.position, exerciseID: exercise.exerciseID,
                setNumber: hold.setNumber, from: Date()
            )
        }
        startTicking()
    }

    func pauseTimer() {
        cancelTick()
        state.timer?.pause(at: Date())
    }

    func resumeTimer() {
        guard state.timer?.isFinished == false else { return }
        cancelTick()
        state.timer?.resume(at: Date())
        startTicking()
    }

    // Stopping a countdown is giving it up: nothing was measured to its end.
    // Stopping a hold that was being counted up is the measurement itself, so
    // what it was held for is written to its set.
    func stopTimer() {
        cancelTick()
        logTheOpenHold()
        state.timer = nil
        endSessionIfNothingIsDone()
    }

    func resetTimer() {
        cancelTick()
        state.timer?.reset()
    }

    // Weak on purpose: there is no deinit to cancel from, because a deinit
    // cannot touch main-actor state.
    //
    // The app stops counting when it is suspended, so the end of the hold is
    // handed to the system as well, for the lock screen to say.
    private func startTicking() {
        if let end = state.timer?.endsAt {
            dependencies.timerAlerts.schedule(.hold, endingAt: end)
        }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                guard let self, self.tick() else { return }
            }
        }
    }

    private func tick() -> Bool {
        guard var timer = state.timer else { return false }
        let now = Date()
        if timer.advance(to: now) {
            state.timer = timer
            return true
        }
        // Nothing ends an open hold but the person: one left running for an
        // hour only stops being counted.
        if timer.countsUp {
            timer.pause(at: now)
            state.timer = timer
            return false
        }
        finish(timer)
        return false
    }

    // Running out ends the countdown and says so. It ticks nothing and never
    // writes a rep or a weight; the one number it may leave is the time it
    // measured, on a set that is itself a span of time.
    private func finish(_ timer: ExerciseTimerUi) {
        state.routine = state.routine.loggingMeasuredSeconds(
            timer.totalSeconds, onSet: timer.setNumber, at: timer.position
        )
        var ended = timer
        ended.finish()
        state.timer = ended
        persistFilledSets(at: [timer.position])
        onTimerFinished?()
    }

    // Whatever stops the count calls its alert off with it: a hold that is
    // paused, stopped or replaced, or whose screen has gone, is not one the
    // lock screen should end. Only running out leaves the alert alone,
    // because that alert is ringing.
    private func cancelTick() {
        stopCounting()
        dependencies.timerAlerts.cancel(.hold)
    }

    private func stopCounting() {
        ticker?.cancel()
        ticker = nil
    }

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
    // destination, so without this the loop keeps ticking and writing for a
    // screen nobody is looking at. The alerts go with the screen too: a
    // countdown with no screen to come back to has nothing to announce.
    func screenWentAway() {
        isOnScreen = false
        cancelTick()
        restClock.pause()
        onTimerFinished = nil
        onRestFinished = nil
    }

    // The countdown is held as an end time, so coming back reads the clock
    // rather than carrying on from the second the screen left on: one that ran
    // out while away is finished here, not frozen under a running label. The
    // handler is restored after that catch-up tick, so an end nobody could see
    // is shown rather than played back as an alarm.
    func screenCameBack(
        announcing announce: @escaping () -> Void, restOver: @escaping () -> Void = {}
    ) {
        isOnScreen = true
        defer {
            onTimerFinished = announce
            onRestFinished = restOver
        }
        restClock.resume()
        guard state.timer?.isRunning == true else { return }
        cancelTick()
        guard tick() else { return }
        startTicking()
    }

    // The app left the front with this screen on it: the phone was locked, or
    // another app opened. Counting stops, as it does when the screen goes, but
    // the lock screen keeps what it was given. Saying the end from there is
    // the whole point, and the screen says nothing about an end it was not in
    // front for.
    func appWentAway() {
        guard isOnScreen else { return }
        stopCounting()
        restClock.suspend()
        onTimerFinished = nil
        onRestFinished = nil
    }

    // And came back: whatever ran out in between is shown as over, in silence,
    // and what is still running carries on counting.
    func appCameBack(
        announcing announce: @escaping () -> Void, restOver: @escaping () -> Void = {}
    ) {
        guard isOnScreen else { return }
        screenCameBack(announcing: announce, restOver: restOver)
    }
}

// MARK: - Persistence

private extension RoutineDetailModel {

    // The timer outlives a reload, but only on its own exercise: an adjustment
    // can leave a different movement where it was started, and a hold must
    // never be logged against a set nobody did.
    func dropTimerIfReplaced() {
        guard let timer = state.timer,
              state.routine.exercises.first(where: { $0.position == timer.position })?
                .exerciseID != timer.exerciseID
        else { return }
        cancelTick()
        state.timer = nil
    }

    // A tutorial outlives a reload on the same terms as the timer: only on its
    // own exercise. Undo does not say what the person wanted to watch, so a
    // player left over a replaced movement is closed rather than swapped.
    func dropTutorialsIfReplaced() {
        let exercises = state.routine.exercises
        if state.expandedVideo?.stillBelongs(among: exercises) == false { state.expandedVideo = nil }
        if state.expandedHowTo?.stillBelongs(among: exercises) == false { state.expandedHowTo = nil }
    }

    // A completed exercise draws no timer, and a control that is gone must not
    // leave the countdown it drove running. Dropping it logs nothing: only
    // finish(_:) leaves the span it measured.
    //
    // With a set named, only the countdown of that set goes: a hold under way
    // is not ended by ticking a set done before it.
    func clearTimer(at position: Int, holding setNumber: Int? = nil) {
        guard let timer = state.timer, timer.position == position,
              setNumber == nil || timer.setNumber == setNumber
        else { return }
        cancelTick()
        state.timer = nil
    }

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
        if now { clearTimer(at: position) }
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

    // MARK: - An open hold

    // What the watch read is written to the set it was timing, if it read
    // anything.
    func logTheOpenHold() {
        guard let timer = state.timer, timer.countsUp else { return }
        let held = timer.elapsed(at: Date())
        guard held > 0 else { return }
        state.routine = state.routine.loggingMeasuredSeconds(
            held, onSet: timer.setNumber, at: timer.position
        )
        persistFilledSets(at: [timer.position])
    }

    // Ticking a set while its hold is still being counted up is stopping the
    // watch: what it read is what was held, unless a time was typed instead.
    func withTheTimeItWasHeldFor(_ set: ExerciseSet, at position: Int) -> ExerciseSet {
        guard let timer = state.timer, timer.countsUp, timer.position == position,
              timer.setNumber == set.setNumber, set.actualSeconds == nil
        else { return set }
        logTheOpenHold()
        guard let held = state.routine.exercises.first(where: { $0.position == position })?
            .sets.first(where: { $0.setNumber == set.setNumber })
        else { return set }
        var ticked = set
        ticked.actualSeconds = held.actualSeconds
        ticked.actualOrigin = held.actualOrigin
        return ticked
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
        guard var day = storedDay, day.startedAt != nil, state.timer == nil else { return }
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
