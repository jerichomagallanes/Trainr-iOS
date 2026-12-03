import Foundation

nonisolated struct RoutineDetailState: Equatable, Sendable {
    var routine = RoutineUi(title: "", exercises: [])
    // The pause after a ticked set. Its own state because it is its own thing:
    // nobody starts it, and it never writes anything.
    var rest: RestTimerUi?
    // How long the session has taken so far, or took. Nil before anything is
    // done, and on a record of a day nobody finished.
    var session: SessionClockUi?
    // The exercise whose page is open over the workout: how to do it, its
    // video and its history. Opened by its name, its menu, or a request to be
    // shown how.
    var detailKey: String?
    var dayNumber = 1
    var weekNumber = 1
    var completesTheWeek = false
    // Which units the client reads and writes; storage stays metric.
    var unitSystem = UnitSystem.metric
    // Nothing is drawn before the stored routine is read, and the completion
    // guard needs it too: loading must not count as finishing the day.
    var isLoaded = false
    var outcome: SessionOutcome?
    var saveFailed = false
    var activeAdjustment: AppliedAdjustment?
    var adjustedBanner: AdjustedBannerUi?
    var isShowingAdjustSheet = false
    var isPickingExercise = false
    var scrollToPosition: Int?
    var undoKeptSets: Int?
    // A day in a week that is over is a record: nothing on it may be written.
    var isReadOnly = false

    // Adjusting is offered by the work left, not by whether an outcome was
    // recorded: a day finished early still has sets to change.
    var hasRemainingWork: Bool {
        !isReadOnly && outcome?.finishKind != .full && routine.hasUnperformedWork
    }
}

// What the adjust flow left behind when it closed. Either way the stored day is
// read again: it may be a different day now.
nonisolated enum AdjustmentReturn: Equatable, Sendable {
    case reload
    case finishEarly
    case guide
}

nonisolated struct SessionSavedEvent: Equatable, Sendable {
    var dayNumber: Int
    var weekNumber: Int
    var performedExercises: Int
    var plannedExercises: Int
}
