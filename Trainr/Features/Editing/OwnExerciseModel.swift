import Foundation
import Observation

nonisolated struct OwnExerciseState: Equatable, Sendable {
    var form = OwnExerciseForm()
    // Another movement already answers to this name.
    var nameIsTaken = false
    // One of theirs being changed, rather than a new one being made.
    var editingKey: String?
    // Whether a workout already has the one being changed. Once one does, how
    // a set of it is counted stays as it is.
    var isInWorkouts = false

    var isEditing: Bool { editingKey != nil }

    var measureIsLocked: Bool { isEditing && isInWorkouts }

    var canBeSaved: Bool { form.isComplete && !nameIsTaken }
}

@Observable
final class OwnExerciseModel {

    private(set) var state = OwnExerciseState()
    private let dependencies: AppDependencies

    // What was typed in the search is most often the name they wanted. Given
    // the key of one of theirs instead, the form is that one, to be changed.
    init(dependencies: AppDependencies, name: String = "", editing key: String? = nil) {
        self.dependencies = dependencies
        if let key, let entry = dependencies.catalog[key], entry.isOwn {
            state.editingKey = key
            state.form = .of(entry)
            state.isInWorkouts = dependencies.attempt("isInWorkouts", {
                try dependencies.ownExercises.isInWorkouts(key: key)
            }) ?? true
        } else {
            self.name(name)
        }
    }

    func name(_ name: String) {
        state.form = state.form.named(name)
        state.nameIsTaken = dependencies.catalog.nameIsTaken(state.form.cleanName, except: state.editingKey)
    }

    func equipment(_ equipment: Equipment) { state.form.equipment = equipment }

    func muscle(_ muscle: MuscleGroup) { state.form.primary = muscle }

    func measure(_ measure: ExerciseMeasure) {
        guard !state.measureIsLocked else { return }
        state.form.measure = measure
    }

    // The key of the movement that was made or changed, or nil when it could
    // not be.
    func save() -> String? {
        guard state.canBeSaved else { return nil }
        let form = state.form
        let saved: CatalogExercise?
        if let key = state.editingKey {
            saved = dependencies.attempt("updateOwnExercise", {
                try dependencies.ownExercises.update(key: key, form: form)
            })
        } else {
            saved = dependencies.attempt("createOwnExercise", {
                try dependencies.ownExercises.create(form)
            })
        }
        if saved == nil { name(form.name) }
        return saved?.key
    }
}
