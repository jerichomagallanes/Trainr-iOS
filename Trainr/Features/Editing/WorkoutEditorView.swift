import SwiftUI

struct WorkoutEditorView: View {

    let state: WorkoutEditorState
    var onRename: (String) -> Void = { _ in }
    var onAddExercises: () -> Void = {}
    var onReplace: (UUID) -> Void = { _ in }
    var onRemove: (UUID) -> Void = { _ in }
    var onMove: (Int, Int) -> Void = { _, _ in }
    var onAddSet: (UUID) -> Void = { _ in }
    var onRemoveSet: (UUID, Int) -> Void = { _, _ in }
    var onRetarget: (UUID, ExerciseSet) -> Void = { _, _ in }
    var onRest: (UUID, Int) -> Void = { _, _ in }
    var onPair: (UUID, UUID) -> Void = { _, _ in }
    var onUnpair: (UUID) -> Void = { _ in }
    var onOpenExercise: (String) -> Void = { _ in }
    var onSave: (String) -> Void = { _ in }
    var onClose: () -> Void = {}

    @State private var askToDiscard = false
    @State private var isReordering = false
    // The movement a superset is being made for.
    @State private var pairing: DraftExercise?

    private var draft: WorkoutDraft { state.draft }

    // The name a workout is saved under when nobody typed one: what it trains
    // most, in the words people use for their own.
    private var suggestedTitle: String { state.focus.title }

    var body: some View {
        ScreenScaffold(onBack: leave, closeInsteadOfBack: true) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                // The reason the button is off, where the button is: a disabled
                // control that does not say why is a dead end.
                if state.hasLoaded && draft.isMissingAnAmount {
                    Text(L10n.editorMissingAmount)
                        .font(.body12)
                        .foregroundStyle(Color.dangerInk)
                }
                PrimaryButton(
                    title: L10n.saveWorkout,
                    isEnabled: state.hasLoaded && draft.canBeSaved
                ) {
                    onSave(suggestedTitle)
                }
            }
        } content: {
            if state.hasLoaded {
                ScreenContent { form }
            } else {
                Spacer()
            }
        }
        // Nothing is saved until Save, so leaving with changes says so first.
        .alert(L10n.editorDiscardTitle, isPresented: $askToDiscard) {
            Button(L10n.editorDiscardConfirm, role: .destructive, action: onClose)
            Button(L10n.editorKeepEditing, role: .cancel) {}
        } message: {
            Text(L10n.editorDiscardMessage)
        }
        .sheet(isPresented: $isReordering) {
            ReorderExercisesSheet(exercises: draft.exercises, onMove: onMove) {
                isReordering = false
            }
        }
        .sheet(item: $pairing) { joining in
            SupersetSheet(
                of: joining,
                exercises: draft.exercises,
                onPick: { partner in
                    pairing = nil
                    onPair(joining.id, partner)
                },
                onDismiss: { pairing = nil }
            )
        }
        // A swipe down would throw the edit away without asking.
        .interactiveDismissDisabled()
    }

    private func leave() {
        if state.hasChanges { askToDiscard = true } else { onClose() }
    }

    @ViewBuilder
    private var form: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Label {
                Text(WorkoutDateFormatter.fullDate(state.date))
                    .font(.body16)
                    .foregroundStyle(Color.onSurface)
            } icon: {
                Image(systemName: "calendar").foregroundStyle(Color.onSurface)
            }
            .font(.body14)

            Text(draft.isNew ? L10n.editorTitleNew : L10n.editorTitleEdit)
                .font(.screenTitle)
                .foregroundStyle(Color.onSurface)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: Spacing.extraSmall) {
                Text(L10n.editorNameLabel)
                    .font(.labelLarge)
                    .foregroundStyle(Color.onSurface)
                // The placeholder is the name it will be saved under if this is
                // left empty, so an empty field is an answer, not an error.
                AppTextField(
                    placeholder: suggestedTitle,
                    text: Binding(get: { draft.title }, set: onRename)
                )
            }

            if draft.exercises.isEmpty {
                Text(L10n.editorEmpty)
                    .font(.body16)
                    .foregroundStyle(Color.onSurfaceMuted)
            } else {
                Label {
                    Text(L10n.minutes(state.minutes) + "  \u{00b7}  "
                        + L10n.exercisesCount(draft.exercises.count))
                        .font(.body14)
                        .foregroundStyle(Color.onSurface)
                } icon: {
                    Image(systemName: "clock").foregroundStyle(Color.onSurface)
                }
                .font(.body14)
            }

            let letters = Supersets.letters(of: draft.exercises.map(\.exercise))
            ForEach(Array(draft.exercises.enumerated()), id: \.element.id) { index, exercise in
                EditorExerciseCard(
                    position: index + 1,
                    draft: exercise,
                    units: state.units,
                    canReorder: draft.exercises.count > 1,
                    supersetLetter: letters[index],
                    onOpen: { onOpenExercise(exercise.exercise.exerciseKey) },
                    onReplace: { onReplace(exercise.id) },
                    onReorder: { isReordering = true },
                    onRemove: { onRemove(exercise.id) },
                    onAddSet: { onAddSet(exercise.id) },
                    onRemoveSet: { onRemoveSet(exercise.id, $0.setNumber) },
                    onRetarget: { onRetarget(exercise.id, $0) },
                    onRest: { onRest(exercise.id, $0) },
                    onPair: { pairing = exercise },
                    onUnpair: { onUnpair(exercise.id) }
                )
            }

            if draft.canTakeAnotherExercise {
                PrimaryButton(title: L10n.editorAddExercise, isPrimary: false, action: onAddExercises)
            } else {
                Text(L10n.editorFull(WorkoutDraft.maxExercises))
                    .font(.body12)
                    .foregroundStyle(Color.onSurfaceMuted)
            }
        }
    }
}

private struct EditorExerciseCard: View {
    let position: Int
    let draft: DraftExercise
    let units: UnitSystem
    let canReorder: Bool
    let supersetLetter: Int?
    let onOpen: () -> Void
    let onReplace: () -> Void
    let onReorder: () -> Void
    let onRemove: () -> Void
    let onAddSet: () -> Void
    let onRemoveSet: (ExerciseSet) -> Void
    let onRetarget: (ExerciseSet) -> Void
    let onRest: (Int) -> Void
    let onPair: () -> Void
    let onUnpair: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var badge: CGFloat = 20

    private var exercise: WorkoutExercise { draft.exercise }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.small) {
                Text("\(position)")
                    .font(.labelLarge)
                    .foregroundStyle(Color.onSurfaceEmphasis)
                    .frame(minWidth: badge, minHeight: badge)
                    .background(Color.surfaceEmphasis, in: Circle())

                // The name is the way into how the movement is done and what
                // was lifted last time, so it reads as the link it is.
                Button(action: onOpen) {
                    Text(exercise.name)
                        .font(.sectionTitle)
                        .foregroundStyle(Color.brandStrong)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L10n.editorOpenExercise)

                menu
            }
            .padding(.leading, Spacing.tight)
            .padding(.vertical, Spacing.extraSmall)

            Rectangle().fill(Color.cardRule).frame(height: 1)

            VStack(alignment: .leading, spacing: Spacing.small) {
                if let supersetLetter {
                    SupersetTag(letter: supersetLetter)
                }
                ExerciseSetTable(
                    measure: exercise.measure,
                    sets: exercise.sets,
                    units: units,
                    onSetChanged: onRetarget,
                    onAddSet: onAddSet,
                    onDeleteSet: onRemoveSet,
                    isPlanning: true,
                    canAddSet: exercise.sets.count < WorkoutDraft.maxSets
                )
                RestChoiceRow(seconds: exercise.restTime ?? 0, onChoose: onRest)
                if draft.isLocked {
                    Text(L10n.editorLoggedStays)
                        .font(.body12)
                        .foregroundStyle(Color.onSurfaceMuted)
                }
            }
            .padding(.horizontal, Spacing.tight)
            .padding(.vertical, Spacing.card)
        }
        .overlay {
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .strokeBorder(Color.cardEdge, lineWidth: 1)
        }
    }

    // A movement with a set already logged stays where it is, so the two
    // actions that would take it away are not offered.
    private var menu: some View {
        Menu {
            if !draft.isLocked {
                Button(L10n.editorReplace, action: onReplace)
            }
            if canReorder {
                Button(L10n.editorReorder, action: onReorder)
                // One or the other: a movement is in a superset or it is not,
                // and the menu offers the way out of whichever.
                if supersetLetter == nil {
                    Button(L10n.editorSupersetAdd, action: onPair)
                } else {
                    Button(L10n.editorSupersetRemove, action: onUnpair)
                }
            }
            if !draft.isLocked {
                Button(L10n.editorRemove, role: .destructive, action: onRemove)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.oneOff(18, .semibold))
                .foregroundStyle(Color.onSurface)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(L10n.editorExerciseOptions(exercise.name))
        .opacity(draft.isLocked && !canReorder ? 0 : 1)
        .disabled(draft.isLocked && !canReorder)
    }
}

extension Array where Element == WorkoutFocus {
    var title: String {
        let names = map(\.label)
        switch names.count {
        case 0: return L10n.workoutDefaultTitle
        case 1: return names[0]
        default: return L10n.joinAndFormat(names[0], names[1])
        }
    }
}

private extension WorkoutFocus {
    var label: String {
        switch self {
        case .chest: L10n.focusChest
        case .back: L10n.focusBack
        case .shoulders: L10n.focusShoulders
        case .arms: L10n.focusArms
        case .core: L10n.focusCore
        case .legs: L10n.focusLegs
        case .cardio: L10n.focusCardio
        case .fullBody: L10n.focusFullBody
        }
    }
}

#Preview {
    var state = WorkoutEditorState()
    state.hasLoaded = true
    state.draft = WorkoutDraft(SampleWorkoutData.weekOne.workoutDays[0])
    state.date = SampleWorkoutData.weekStart
    state.focus = [.chest, .arms]
    state.minutes = 42
    return WorkoutEditorView(state: state)
}
