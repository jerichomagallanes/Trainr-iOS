import Foundation
import Observation

// Read off the sets that remain, with the same estimate the session header
// shows. Nil only without a profile to estimate for, on an unadjusted day.
nonisolated struct DerivedDay: Equatable, Sendable {
    var minutes: Int
    var exerciseCount: Int
    var equipment: [String]
}

nonisolated struct WeeklyPlanDay: Identifiable, Equatable, Sendable {
    var day: WorkoutDay
    var date: Date
    var isToday = false
    var isPast = false
    var finishKind: FinishKind?
    var isAdjusted = false
    var derived: DerivedDay?

    var id: UUID { day.id }

    // Derived, not stored: a session moved to a later day stops being missed on
    // its own, with no flag to correct. A day holding work that was logged was
    // not missed, whether or not it was ever closed.
    var isMissed: Bool { isUnfinishedAndPast && !day.hasPerformedWork }

    var isPartlyDone: Bool { isUnfinishedAndPast && day.hasPerformedWork }

    private var isUnfinishedAndPast: Bool { isPast && day.status != .completed }

    var isFrozen: Bool { isPast || day.status == .completed }

    var sessionClock: SessionClockUi? { SessionClockUi.of(day) }

    // Logged work is never touched, so a workout that holds any cannot be
    // taken away; a finished or past one is a record and cannot be reshaped.
    var canBeDeleted: Bool { !isFrozen && !day.hasPerformedWork }
}

// A day of the week with no workout on it yet and still to come: where one can
// be added or copied to.
nonisolated struct FreeDay: Identifiable, Equatable, Sendable {
    var dayNumber: Int
    var date: Date

    var id: Int { dayNumber }
}

nonisolated struct WeeklyPlanState: Equatable, Sendable {
    var plan = SampleWorkoutData.weekOne
    var days: [WeeklyPlanDay] = []
    var weekStart = SampleWorkoutData.weekStart
    var weekEnd = SampleWorkoutData.weekEnd
    var weekHasEnded = false
    // An empty plan and a plan not read yet must never be mistaken for one
    // another.
    var hasLoaded = false
    var hasPlan = false
    // The newest week is the one being trained; which a week is belongs to the
    // week, not to the screen it was opened from.
    var isCurrentWeek = false
    var canStartNextWeek = false
    var canAddWeek = false
    var todayAdjustment: TodayAdjustmentKind?
    var todayPreference: TrainingPreference?
    // The way into the preferences screen is offered only once there is
    // something to find there.
    var hasMemory = false
    // Empty for any week but the one being trained: an older week is a record.
    var freeDays: [FreeDay] = []

    // What "Build my own week" would take away: every workout nothing was
    // logged in. Whatever was trained stays, whenever it was.
    var untrainedDays: [WeeklyPlanDay] { days.filter { !$0.day.hasPerformedWork } }

    // A day already passed is never offered as "today's workout". Nil once
    // every session is done, so a finished week leads to the next one instead.
    // A day that has passed is offered only while the week is still running:
    // once its dates have run out that day is a record and cannot be trained.
    var nextWorkout: WeeklyPlanDay? {
        let upcoming = days.first { !$0.isPast && !$0.day.countsAsCompleted }
        if upcoming != nil || weekHasEnded { return upcoming }
        return days.first { !$0.day.countsAsCompleted }
    }

    var nextWorkoutIsToday: Bool { nextWorkout?.isToday == true }

    // The session under way, if there is one: begun and not finished, in a
    // week that can still be trained. The newest, should two be open at once.
    // Whether it has stood too long to count is the clock's to say, since
    // that changes as the screen is looked at.
    var liveSession: WeeklyPlanDay? {
        guard !weekHasEnded else { return nil }
        return days.filter { $0.day.startedAt != nil && $0.day.completedAt == nil }
            .max { ($0.day.startedAt ?? .distantPast) < ($1.day.startedAt ?? .distantPast) }
    }
}

@Observable
final class WeeklyPlanModel {

    private(set) var state = WeeklyPlanState()

    private let dependencies: AppDependencies
    private let requestedWeekNumber: Int?
    private var finishKinds: [UUID: FinishKind] = [:]
    private var adjustedDayIDs: Set<UUID> = []
    private var user: UserProfile?

    init(dependencies: AppDependencies, weekNumber: Int? = nil) {
        self.dependencies = dependencies
        self.requestedWeekNumber = weekNumber.flatMap { $0 > 0 ? $0 : nil }
    }

    func refresh() {
        let store = dependencies.store
        user = dependencies.attempt("currentUser", { try store.currentUser() })
        let newest = user.flatMap { owner in
            dependencies.attempt("newestPlan", { try store.plan(for: owner.id, weekNumber: nil) })
        }
        // The week home draws is the newest one; a second is read only when
        // another screen asked for one that is not.
        let stored: WeeklyPlan?
        if let user, let number = requestedWeekNumber, number != newest?.weekNumber {
            stored = dependencies.attempt(
                "plan", { try store.plan(for: user.id, weekNumber: number) }
            )
        } else {
            stored = newest
        }

        guard let stored else {
            state = WeeklyPlanState(hasLoaded: true, hasPlan: false)
            return
        }
        let dayIDs = stored.workoutDays.map(\.id)
        let outcomes = dependencies.attempt("outcomes", { try store.outcomes(dayIDs: dayIDs) }) ?? []
        finishKinds = Dictionary(
            outcomes.map { ($0.dayID, $0.finishKind) }, uniquingKeysWith: { first, _ in first }
        )
        let adjustments = dependencies.attempt("activeAdjustments", {
            try store.activeAdjustments(dayIDs: dayIDs)
        }) ?? []
        adjustedDayIDs = Set(adjustments.map(\.dayID))
        state = Self.state(
            for: stored,
            isCurrentWeek: stored.weekNumber == newest?.weekNumber,
            // Read off the newest week, not the one being looked at: an old week
            // is always finished, and that says nothing about whether the plan
            // is ready for another.
            canAddWeek: newest?.isReadyForTheNextWeek() ?? false,
            finishKinds: finishKinds,
            adjustedDayIDs: adjustedDayIDs
        )
        .deriving(user: user, catalog: dependencies.catalog)
        readMemory()
    }

    // Only ever about today, and only while today is still to be trained: a
    // card about a session that is over has nothing to offer.
    private func readMemory() {
        guard let user, state.isCurrentWeek else { return }
        let store = dependencies.store
        let preferences = dependencies
            .attempt("preferences", { try store.preferences(userID: user.id) }) ?? []
        let notes = dependencies.attempt("notes", { try store.notes(userID: user.id) }) ?? []
        state.hasMemory = !preferences.isEmpty || !notes.isEmpty

        guard let today = state.days.first(where: {
            $0.isToday && !$0.isFrozen && $0.finishKind == nil
        }) else { return }

        state.todayAdjustment = dependencies.attempt(
            "activeAdjustment", { try store.activeAdjustment(dayID: today.day.id) }
        )?.reason.todayKind
        guard state.todayAdjustment == nil else { return }

        let weekday = WorkoutWeek.isoWeekday(of: today.date)
        state.todayPreference = preferences.first { $0.kind == .timeLimit && $0.weekday == weekday }
    }

    // The slots never move: dragging swaps sessions between fixed weekdays.
    func moveDay(from: Int, to: Int) {
        guard state.hasPlan else { return }
        let plan = state.plan
        let reordered = Self.reorderedDays(plan.workoutDays, from: from, to: to)
        guard reordered != plan.workoutDays else { return }

        var moved = plan
        moved.workoutDays = reordered.sorted { $0.dayNumber < $1.dayNumber }
        state = Self.state(
            for: moved, isCurrentWeek: state.isCurrentWeek, canAddWeek: state.canAddWeek,
            finishKinds: finishKinds, adjustedDayIDs: adjustedDayIDs
        )
        .deriving(user: user, catalog: dependencies.catalog)

        let before = Dictionary(uniqueKeysWithValues: plan.workoutDays.map { ($0.id, $0.dayNumber) })
        for day in reordered where before[day.id] != day.dayNumber {
            dependencies.attempt("updateDay", { try dependencies.store.updateDay(day) })
        }
        // The cards describe the session sitting in today's slot, which the
        // drag may have changed.
        readMemory()
    }

    func deleteDay(_ dayID: UUID) {
        guard state.isCurrentWeek,
              state.days.first(where: { $0.day.id == dayID })?.canBeDeleted == true else { return }
        let store = dependencies.store
        let planID = state.plan.id
        dependencies.attempt("deleteDays", { try store.deleteDays(ids: [dayID], planID: planID) })
        refresh()
    }

    // The same workout on another day, with nothing of how the first one went.
    func duplicateDay(_ dayID: UUID, to dayNumber: Int) {
        guard let user,
              let source = state.plan.workoutDays.first(where: { $0.id == dayID }),
              state.freeDays.contains(where: { $0.dayNumber == dayNumber }) else { return }
        var copy = source.unlogged()
        copy.dayNumber = dayNumber
        let described = copy.described(for: user, catalog: dependencies.catalog)
        let store = dependencies.store
        let planID = state.plan.id
        dependencies.attempt("saveEditedDay", { try store.saveEditedDay(described, planID: planID) })
        refresh()
    }

    // Leaves the week holding only what was trained, for the client to fill.
    func buildMyOwnWeek() {
        guard state.isCurrentWeek else { return }
        let untrained = state.untrainedDays.map(\.day.id)
        guard !untrained.isEmpty else { return }
        let store = dependencies.store
        let planID = state.plan.id
        dependencies.attempt("deleteDays", { try store.deleteDays(ids: untrained, planID: planID) })
        refresh()
    }

    // A completed day stays put, and nothing may be dragged across it.
    static func reorderedDays(_ days: [WorkoutDay], from: Int, to: Int) -> [WorkoutDay] {
        guard from != to, days.indices.contains(from), days.indices.contains(to) else { return days }
        let crossed = from < to ? from...to : to...from
        guard !crossed.contains(where: { days[$0].status == .completed }) else { return days }

        let slots = days.map(\.dayNumber)
        var moved = days
        moved.insert(moved.remove(at: from), at: to)
        return moved.enumerated().map { index, day in
            var renumbered = day
            renumbered.dayNumber = slots[index]
            return renumbered
        }
    }

    static func state(
        for plan: WeeklyPlan,
        isSample: Bool = false,
        isCurrentWeek: Bool = true,
        // A fact about the newest week however old the one being read is: a
        // week added while another is being trained would move home onto it.
        canAddWeek: Bool? = nil,
        finishKinds: [UUID: FinishKind] = [:],
        adjustedDayIDs: Set<UUID> = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> WeeklyPlanState {
        let start = plan.weekStartDate(calendar: calendar)
        let readyForTheNext = plan.isReadyForTheNextWeek(now: now, calendar: calendar)
        let today = WorkoutWeek.startOfDay(now, calendar: calendar)
        let taken = Set(plan.workoutDays.map(\.dayNumber))

        return WeeklyPlanState(
            plan: plan,
            days: plan.workoutDays.map { day in
                let date = WorkoutWeek.date(of: day.dayNumber, startingFrom: start)
                return WeeklyPlanDay(
                    day: day,
                    date: date,
                    isToday: date == today,
                    isPast: date < today,
                    finishKind: finishKinds[day.id],
                    isAdjusted: adjustedDayIDs.contains(day.id)
                )
            },
            weekStart: start,
            weekEnd: WorkoutWeek.date(of: Constants.Workout.daysPerWeek, startingFrom: start),
            weekHasEnded: WorkoutWeek.hasEnded(
                weekStartingAt: start, now: now, calendar: calendar
            ),
            hasLoaded: true,
            hasPlan: !isSample,
            isCurrentWeek: isCurrentWeek,
            canStartNextWeek: !isSample && readyForTheNext,
            canAddWeek: canAddWeek ?? (!isSample && readyForTheNext),
            freeDays: !isCurrentWeek || isSample ? [] : (1...Constants.Workout.daysPerWeek)
                .filter { !taken.contains($0) }
                .map { FreeDay(dayNumber: $0, date: WorkoutWeek.date(of: $0, startingFrom: start)) }
                .filter { $0.date >= today }
        )
    }
}

nonisolated extension WeeklyPlanState {

    // duration, exerciseCount and equipment are generator outputs that applying
    // an adjustment deliberately leaves alone, so undo can restore the day
    // exactly. The card is therefore read from the sets that remain.
    func deriving(user: UserProfile?, catalog: any ExerciseCatalog) -> WeeklyPlanState {
        var derived = self
        derived.days = days.map { planDay in
            guard user != nil || planDay.day.isAdjustedToday else { return planDay }
            var adjusted = planDay
            adjusted.derived = DerivedDay(
                minutes: user.map { planDay.day.remainingMinutes($0, catalog) }
                    ?? planDay.day.duration,
                exerciseCount: planDay.day.derivedExerciseCount,
                equipment: planDay.day.derivedEquipment(catalog)
            )
            return adjusted
        }
        return derived
    }
}
