import Foundation
import Observation

nonisolated struct OwnExerciseState: Equatable, Sendable {
    var form = OwnExerciseForm()
    // Another movement already answers to this name.
    var nameIsTaken = false

    var canBeSaved: Bool { form.isComplete && !nameIsTaken }
}

@Observable
final class OwnExerciseModel {

    private(set) var state = OwnExerciseState()
    private let dependencies: AppDependencies

    // What was typed in the search is most often the name they wanted.
    init(dependencies: AppDependencies, name: String = "") {
        self.dependencies = dependencies
        self.name(name)
    }

    func name(_ name: String) {
        state.form = state.form.named(name)
        state.nameIsTaken = dependencies.catalog.nameIsTaken(state.form.cleanName)
    }

    func equipment(_ equipment: Equipment) { state.form.equipment = equipment }

    func muscle(_ muscle: MuscleGroup) { state.form.primary = muscle }

    func measure(_ measure: ExerciseMeasure) { state.form.measure = measure }

    // The key of the movement that was made, or nil when it could not be.
    func save() -> String? {
        guard state.canBeSaved else { return nil }
        let form = state.form
        let made = dependencies.attempt("createOwnExercise", {
            try dependencies.ownExercises.create(form)
        })
        if made == nil { name(form.name) }
        return made?.key
    }
}
