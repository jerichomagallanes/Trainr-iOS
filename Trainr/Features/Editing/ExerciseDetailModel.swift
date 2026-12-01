import Foundation
import Observation

nonisolated struct LoggedSessionUi: Identifiable, Equatable, Sendable {
    var dayID: UUID
    var title: String
    var date: Date
    var sets: [PerformedSet]

    var id: UUID { dayID }
}

nonisolated struct ChartPoint: Equatable, Sendable {
    var date: Date
    var value: Double
}

nonisolated struct ExerciseDetailState: Equatable, Sendable {
    // One the client made: there is no technique to show for it.
    var isOwn = false
    // One of theirs still on their list, so still theirs to change or delete.
    var canChange = false
    var name = ""
    var equipment = Equipment.none
    var measure = ExerciseMeasure.reps
    var primary: MuscleGroup?
    var secondary: [MuscleGroup] = []
    var summary = ""
    var steps: [String] = []
    var videoURL: String?
    var cautions: [Injury] = []
    var units = UnitSystem.metric
    // Newest first.
    var sessions: [LoggedSessionUi] = []
    var records = ExerciseRecords()
    // Oldest first, one point a session.
    var chart: [ChartPoint] = []
}

@Observable
final class ExerciseDetailModel {

    private(set) var state = ExerciseDetailState()
    let exerciseKey: String
    private let dependencies: AppDependencies

    init(dependencies: AppDependencies, exerciseKey: String) {
        self.dependencies = dependencies
        self.exerciseKey = exerciseKey
        reload()
    }

    // Read again after one of theirs was changed, so the page shows it as it
    // now is.
    func reload() {
        let store = dependencies.store
        let user = dependencies.attempt("currentUser", { try store.currentUser() })
        let movement = dependencies.catalog[exerciseKey]
        let sessions = user.flatMap { owner in
            dependencies.attempt("exerciseSessions", {
                try store.exerciseSessions(userID: owner.id, exerciseKey: exerciseKey)
            })
        } ?? []
        state = ExerciseDetailState(
            isOwn: movement?.isOwn == true,
            canChange: movement?.isOwn == true && dependencies.catalog.own.contains { $0.key == exerciseKey },
            name: movement?.name ?? "",
            equipment: movement?.equipment ?? Equipment.none,
            measure: movement?.measure ?? .reps,
            primary: movement?.primary,
            secondary: movement?.secondary ?? [],
            summary: movement?.summary ?? "",
            steps: movement?.steps ?? [],
            videoURL: ExerciseVideoCatalog.url(for: exerciseKey),
            cautions: movement.map { InjuryGuard.cautions(for: $0, injuries: user?.injuries ?? []) } ?? [],
            units: user?.weightUnits ?? .metric,
            sessions: sessions.map {
                LoggedSessionUi(dayID: $0.dayID, title: $0.title, date: Self.date(of: $0), sets: $0.sets)
            },
            records: ExerciseRecords(sessions),
            chart: sessions.bestPerSession.map { ChartPoint(date: Self.date(of: $0.session), value: $0.best) }
        )
    }

    // True once it is off the client's list.
    func delete() -> Bool {
        guard state.canChange else { return false }
        return dependencies.attempt("deleteOwnExercise", {
            try dependencies.ownExercises.delete(key: exerciseKey)
            return true
        }) ?? false
    }

    // The day's date as every other screen works it out: the week's anchor
    // plus the slot, with the day the week was made standing in for an anchor
    // a plan stored before anchors existed does not have.
    private static func date(of session: ExerciseSession) -> Date {
        WorkoutWeek.date(
            of: session.dayNumber,
            startingFrom: session.weekStart ?? WorkoutWeek.startOfDay(session.weekCreatedAt)
        )
    }
}
