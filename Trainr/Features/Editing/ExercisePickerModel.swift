import Foundation
import Observation

nonisolated struct PickerExercise: Identifiable, Equatable, Sendable {
    var key: String
    var name: String
    var primary: MuscleGroup
    var equipment: Equipment
    // One the client made themselves.
    var isOwn = false
    // Already in the workout being edited, so it cannot be added a second time.
    var isInWorkout = false
    var isSelected = false

    var id: String { key }
}

nonisolated struct ExercisePickerState: Equatable, Sendable {
    var query = ""
    var equipment: Set<Equipment> = []
    var muscles: Set<MuscleGroup> = []
    // Replacing one movement, as opposed to adding any number of them.
    var isReplacing = false
    var suggested: [PickerExercise] = []
    var recent: [PickerExercise] = []
    var yours: [PickerExercise] = []
    var results: [PickerExercise] = []
    // In the order they were ticked, which is the order they join the workout.
    var selected: [String] = []
    // How many more the workout can take.
    var room = WorkoutDraft.maxExercises

    // Searching or filtering is asking a question, and the shortcuts above the
    // list are not an answer to it.
    var isNarrowed: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty || !equipment.isEmpty || !muscles.isEmpty
    }
}

@Observable
final class ExercisePickerModel {

    private(set) var state = ExercisePickerState()

    private let catalog: any ExerciseCatalog
    private let library: ExerciseLibrary
    private let inWorkout: Set<String>
    private let replacing: String?
    private let owned: Set<Equipment>
    private let injuries: [Injury]
    private let recentKeys: [String]

    // What the editor is holding, which only it knows: the picker is opened on
    // a draft that has not been saved anywhere.
    init(
        dependencies: AppDependencies,
        userID: UUID?,
        owned: Set<Equipment>,
        injuries: [Injury],
        inWorkout: Set<String>,
        replacing: String?,
        room: Int
    ) {
        catalog = dependencies.catalog
        library = ExerciseLibrary(catalog: dependencies.catalog)
        self.inWorkout = inWorkout
        self.replacing = replacing
        self.owned = owned
        self.injuries = injuries
        let store = dependencies.store
        recentKeys = userID.flatMap { id in
            dependencies.attempt(
                "recentExerciseKeys", { try store.recentExerciseKeys(userID: id, limit: Self.recentCount) }
            )
        } ?? []
        state.isReplacing = replacing != nil
        state.room = room
        publish()
    }

    func search(_ query: String) {
        state.query = query
        publish()
    }

    func filter(equipment: Set<Equipment>, muscles: Set<MuscleGroup>) {
        state.equipment = equipment
        state.muscles = muscles
        publish()
    }

    // What the sheet's button promises before anything is applied.
    func count(equipment: Set<Equipment>, muscles: Set<MuscleGroup>) -> Int {
        library.matching(state.query, equipment: equipment, muscles: muscles).count
    }

    func toggle(_ exerciseKey: String) {
        guard !inWorkout.contains(exerciseKey) else { return }
        if let index = state.selected.firstIndex(of: exerciseKey) {
            state.selected.remove(at: index)
        } else if state.selected.count < state.room {
            state.selected.append(exerciseKey)
        }
        publish()
    }

    // One they have just made. Adding, it arrives ticked: they made it to use
    // it, and what was ticked before it is still ticked.
    func created(_ exerciseKey: String) {
        if !state.isReplacing, !state.selected.contains(exerciseKey),
           state.selected.count < state.room {
            state.selected.append(exerciseKey)
        }
        publish()
    }

    // One of theirs has been deleted, so it is no longer there to tick.
    func refresh() {
        let offered = Set((catalog.own + catalog.all).map(\.key))
        state.selected.removeAll { !offered.contains($0) }
        publish()
    }

    private func publish() {
        state.suggested = replacing.map { target in
            library.alternatives(to: target, owned: owned, injuries: injuries, taken: inWorkout)
                .map(row)
        } ?? []
        state.recent = recentKeys.filter { $0 != replacing }.compactMap { catalog[$0] }.map(row)
        state.yours = catalog.own.filter { $0.key != replacing }.map(row)
        state.results = library.matching(
            state.query, equipment: state.equipment, muscles: state.muscles
        ).map(row)
    }

    private func row(_ exercise: CatalogExercise) -> PickerExercise {
        PickerExercise(
            key: exercise.key,
            name: exercise.name,
            primary: exercise.primary,
            equipment: exercise.equipment,
            isOwn: exercise.isOwn,
            // The movement being replaced is in the workout too, and picking
            // it again would be replacing it with itself.
            isInWorkout: inWorkout.contains(exercise.key),
            isSelected: state.selected.contains(exercise.key)
        )
    }

    private static let recentCount = 8
}
