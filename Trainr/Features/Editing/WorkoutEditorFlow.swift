import SwiftUI

// Where the editor can go from itself. The draft is the flow's, so these carry
// the step and nothing of what is being edited.
enum EditorStep: Hashable {
    case picker(replacing: UUID?)
    case detail(exerciseKey: String, replacing: UUID?, offered: Bool)
    case ownExercise(name: String, replacing: UUID?)
    case editOwnExercise(exerciseKey: String)
}

// The whole edit, from opening a workout to saving it or throwing it away, on
// a stack of its own over the plan. The draft lives in one model that lasts
// exactly as long as this does, so it is there for the picker and the exercise
// page and gone the moment the cover comes down.
struct WorkoutEditorFlow: View {

    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.dismiss) private var dismiss

    let target: EditTarget

    @State private var model: WorkoutEditorModel?
    @State private var path: [EditorStep] = []
    // What the form and the exercise page hand back to the list they were
    // opened from: one of the client's own was made, or one was deleted.
    @State private var createdKey: String?
    @State private var deletions = 0
    // Changes made to one of theirs from the form, for the pages under it.
    @State private var edits = 0

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let model {
                    WorkoutEditorView(
                        state: model.state,
                        onRename: model.rename,
                        onAddExercises: { path.append(.picker(replacing: nil)) },
                        onReplace: { path.append(.picker(replacing: $0)) },
                        onRemove: model.remove,
                        onMove: model.move,
                        onAddSet: model.addSet,
                        onRemoveSet: { model.removeSet($1, from: $0) },
                        onRetarget: model.retarget,
                        onRest: { model.rest($0, seconds: $1) },
                        onPair: { model.pair($0, with: $1) },
                        onUnpair: model.unpair,
                        onOpenExercise: {
                            path.append(.detail(exerciseKey: $0, replacing: nil, offered: false))
                        },
                        onSave: { if model.save(fallbackTitle: $0) { dismiss() } },
                        onClose: { dismiss() }
                    )
                } else {
                    Color.surfacePage.ignoresSafeArea()
                }
            }
            .navigationDestination(for: EditorStep.self) { step in
                if let model { destination(for: step, model) }
            }
        }
        .task {
            guard model == nil else { return }
            let editor = WorkoutEditorModel(dependencies: dependencies, target: target)
            editor.load()
            model = editor
            // A day that can no longer be edited (finished, or its date gone
            // by while the app was away) has no form to show.
            if editor.state.isUnavailable { dismiss() }
        }
    }

    @ViewBuilder
    private func destination(for step: EditorStep, _ model: WorkoutEditorModel) -> some View {
        switch step {
        case .picker(let replacing):
            let draft = model.state.draft
            ExercisePickerView(
                makeModel: {
                    ExercisePickerModel(
                        dependencies: dependencies,
                        userID: model.userID,
                        owned: model.ownedEquipment,
                        injuries: model.injuries,
                        inWorkout: draft.keysInUse,
                        replacing: draft.exercises.first { $0.id == replacing }?.exercise.exerciseKey,
                        room: WorkoutDraft.maxExercises - draft.exercises.count
                    )
                },
                onReplaceWith: { key in
                    if let replacing { model.replace(replacing, with: key) }
                    path = []
                },
                onOpenExercise: { key in
                    path.append(.detail(
                        exerciseKey: key, replacing: replacing,
                        offered: !model.state.draft.keysInUse.contains(key)
                    ))
                },
                onCreateOwn: { name in
                    path.append(.ownExercise(name: name, replacing: replacing))
                },
                onAddSelected: { keys in
                    model.add(keys)
                    path = []
                },
                onBack: { if !path.isEmpty { path.removeLast() } },
                created: createdKey,
                onCreatedHandled: { createdKey = nil },
                ownChanges: deletions + edits
            )
        case .detail(let exerciseKey, let replacing, let offered):
            ExerciseDetailScreen(
                exerciseKey: exerciseKey,
                offer: !offered ? nil : (replacing == nil ? .add : .replace),
                onAccept: {
                    if let replacing {
                        model.replace(replacing, with: exerciseKey)
                    } else {
                        model.add([exerciseKey])
                    }
                    path = []
                },
                onEdit: { path.append(.editOwnExercise(exerciseKey: exerciseKey)) },
                onDeleted: {
                    deletions += 1
                    if !path.isEmpty { path.removeLast() }
                },
                onBack: { if !path.isEmpty { path.removeLast() } },
                edits: edits
            )
        case .editOwnExercise(let exerciseKey):
            // Changed, it is changed in the workout being edited too, which is
            // about to be saved over what is stored.
            OwnExerciseScreen(
                name: "", editing: exerciseKey,
                onSaved: { key in
                    model.ownExerciseChanged(key)
                    edits += 1
                    if !path.isEmpty { path.removeLast() }
                },
                onBack: { if !path.isEmpty { path.removeLast() } }
            )
        case .ownExercise(let name, let replacing):
            // Made while replacing, it is the replacement, as a tap on any
            // other row would have been. Made while adding, it goes back to
            // the list ticked, beside whatever was ticked before it.
            OwnExerciseScreen(
                name: name,
                onSaved: { key in
                    if let replacing {
                        model.replace(replacing, with: key)
                        path = []
                    } else {
                        createdKey = key
                        if !path.isEmpty { path.removeLast() }
                    }
                },
                onBack: { if !path.isEmpty { path.removeLast() } }
            )
        }
    }
}
