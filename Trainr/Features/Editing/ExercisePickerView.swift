import SwiftUI

// Owns its model for as long as it is on screen. The model is made on first
// appearance rather than passed in: built by the caller, it would be rebuilt
// every time the caller redrew, and what was typed and ticked would go with it.
struct ExercisePickerView: View {

    let makeModel: () -> ExercisePickerModel
    var onReplaceWith: (String) -> Void = { _ in }
    var onOpenExercise: (String) -> Void = { _ in }
    var onCreateOwn: (String) -> Void = { _ in }
    var onAddSelected: ([String]) -> Void = { _ in }
    var onBack: () -> Void = {}
    // What the two pages opened from here hand back: one of the client's own
    // was made, or one was deleted.
    var created: String?
    var onCreatedHandled: () -> Void = {}
    // Counts the deletions and changes made to their own from the pages
    // opened from here, so the list shows them as they now are.
    var ownChanges = 0

    @State private var model: ExercisePickerModel?

    var body: some View {
        Group {
            if let model {
                ExercisePickerContent(
                    state: model.state,
                    onSearch: model.search,
                    onFilter: model.filter,
                    countFor: model.count,
                    onToggle: model.toggle,
                    onReplaceWith: onReplaceWith,
                    onOpenExercise: { leaving(); onOpenExercise($0) },
                    onCreateOwn: { leaving(); onCreateOwn($0) },
                    onAddSelected: { onAddSelected(model.state.selected) },
                    onBack: onBack
                )
            } else {
                Color.surfacePage.ignoresSafeArea()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if model == nil { model = makeModel() } }
        .onChange(of: created) { _, key in
            guard let key else { return }
            model?.created(key)
            onCreatedHandled()
        }
        .onChange(of: ownChanges) { model?.refresh() }
    }

    // A search left focused comes back focused, and the keyboard it brings
    // back sits over the button that adds what was just ticked.
    private func leaving() {
        KeyboardDismiss.now()
    }
}

struct ExercisePickerContent: View {

    let state: ExercisePickerState
    var onSearch: (String) -> Void = { _ in }
    var onFilter: (Set<Equipment>, Set<MuscleGroup>) -> Void = { _, _ in }
    var countFor: (Set<Equipment>, Set<MuscleGroup>) -> Int = { _, _ in 0 }
    var onToggle: (String) -> Void = { _ in }
    var onReplaceWith: (String) -> Void = { _ in }
    var onOpenExercise: (String) -> Void = { _ in }
    var onCreateOwn: (String) -> Void = { _ in }
    var onAddSelected: () -> Void = {}
    var onBack: () -> Void = {}

    @State private var showEquipment = false
    @State private var showMuscles = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: onBack)

            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(state.isReplacing ? L10n.pickerTitleReplace : L10n.pickerTitleAdd)
                    .font(.screenTitle)
                    .foregroundStyle(Color.onSurface)
                    .accessibilityAddTraits(.isHeader)
                AppTextField(
                    placeholder: L10n.pickerSearch,
                    text: Binding(get: { state.query }, set: onSearch)
                )
                HStack(spacing: Spacing.tight) {
                    FilterButton(
                        label: equipmentLabel, isActive: !state.equipment.isEmpty
                    ) { showEquipment = true }
                    FilterButton(
                        label: muscleLabel, isActive: !state.muscles.isEmpty
                    ) { showMuscles = true }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.small)

            list
        }
        .background(Color.surfacePage)
        // Replacing ends on the tap, so only adding has anything to confirm.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !state.isReplacing {
                PrimaryButton(
                    title: state.selected.isEmpty
                        ? L10n.pickerAddNone : L10n.pickerAddCount(state.selected.count),
                    isEnabled: !state.selected.isEmpty,
                    action: onAddSelected
                )
                .padding(Spacing.large)
                .pinnedBar()
            }
        }
        .sheet(isPresented: $showEquipment) {
            EquipmentFilterSheet(
                chosen: state.equipment,
                countFor: { countFor($0, state.muscles) },
                onApply: {
                    showEquipment = false
                    onFilter($0, state.muscles)
                }
            )
        }
        .sheet(isPresented: $showMuscles) {
            MuscleFilterSheet(
                chosen: state.muscles,
                countFor: { countFor(state.equipment, $0) },
                onApply: {
                    showMuscles = false
                    onFilter(state.equipment, $0)
                }
            )
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                // First in the list, so it is the next thing seen by someone
                // whose search has just come back empty, and it takes what
                // they typed with it: that is nearly always the name they wanted.
                QuietAction(title: L10n.pickerCreateOwn) {
                    onCreateOwn(state.query.trimmingCharacters(in: .whitespaces))
                }
                .padding(.horizontal, Spacing.screen)
                if !state.isNarrowed && !state.suggested.isEmpty {
                    heading(L10n.pickerSuggested)
                    rows(state.suggested, in: "suggested")
                }
                if !state.isNarrowed && !state.recent.isEmpty {
                    heading(L10n.pickerRecent)
                    rows(state.recent, in: "recent")
                }
                if !state.isNarrowed && !state.yours.isEmpty {
                    heading(L10n.pickerYours)
                    rows(state.yours, in: "yours")
                }
                heading(state.isNarrowed ? L10n.pickerResults(state.results.count) : L10n.pickerAll)
                if state.results.isEmpty {
                    Text(L10n.pickerNothingFound)
                        .font(.body16)
                        .foregroundStyle(Color.onSurfaceMuted)
                        .padding(.horizontal, Spacing.screen)
                        .padding(.vertical, Spacing.medium)
                }
                rows(state.results, in: "all")
            }
            .padding(.bottom, Spacing.large)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.sectionTitle)
            .foregroundStyle(Color.onSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.medium)
            .padding(.bottom, Spacing.extraSmall)
            .accessibilityAddTraits(.isHeader)
    }

    // The same movement can sit under two headings, so a row is told apart by
    // the section it is in as well as by what it is.
    private func rows(_ exercises: [PickerExercise], in section: String) -> some View {
        ForEach(exercises) { exercise in
            ExerciseRow(
                exercise: exercise,
                isReplacing: state.isReplacing,
                // One tap on a row does the one thing the screen was opened
                // for: it ticks a movement to add, or it is the replacement.
                onPick: {
                    if state.isReplacing { onReplaceWith(exercise.key) } else { onToggle(exercise.key) }
                },
                onOpen: { onOpenExercise(exercise.key) }
            )
            .id("\(section):\(exercise.key)")
        }
    }

    private var equipmentLabel: String {
        switch state.equipment.count {
        case 0: L10n.pickerAllEquipment
        case 1: state.equipment.first?.displayName ?? L10n.pickerAllEquipment
        default: L10n.pickerEquipmentChosen(state.equipment.count)
        }
    }

    private var muscleLabel: String {
        switch state.muscles.count {
        case 0: L10n.pickerAllMuscles
        case 1: state.muscles.first?.displayText ?? L10n.pickerAllMuscles
        default: L10n.pickerMusclesChosen(state.muscles.count)
        }
    }
}

// Filled once it is narrowing the list, the way a chosen chip is everywhere
// else in the app, so a filter left on is never mistaken for one that is off.
private struct FilterButton: View {
    let label: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.labelLarge)
                .foregroundStyle(isActive ? Color.onSurfaceSelected : .onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, Spacing.tight)
                .frame(maxWidth: .infinity, minHeight: ComponentHeight.field)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(
            isActive ? Color.surfaceSelected : .surfaceCard,
            in: RoundedRectangle(cornerRadius: CornerRadius.medium)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .strokeBorder(Color.outlineControl, lineWidth: 1)
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

private struct ExerciseRow: View {
    let exercise: PickerExercise
    let isReplacing: Bool
    let onPick: () -> Void
    let onOpen: () -> Void

    // A movement already in the workout cannot be in it twice. It stays in the
    // list, greyed and labelled, because vanishing would read as missing.
    private var isAvailable: Bool { !exercise.isInWorkout }

    private var subtitle: String {
        if !isAvailable { return L10n.pickerInWorkout }
        if exercise.isOwn {
            return L10n.ownTagAndMuscleFormat(L10n.ownTag, exercise.primary.displayText)
        }
        return exercise.primary.displayText
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onPick) {
                HStack(spacing: Spacing.tight) {
                    exercise.equipment.icon
                        .resizable()
                        .scaledToFit()
                        .frame(width: 28, height: 28)
                        .frame(width: 44, height: 44)
                        .background(Color.surfaceSunken, in: Circle())
                        .overlay(Circle().strokeBorder(Color.outlineControl, lineWidth: 1.5))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(exercise.name)
                            .font(.sectionTitle)
                            .foregroundStyle(Color.onSurface)
                        Text(subtitle)
                            .font(.body14)
                            .foregroundStyle(Color.onSurfaceMuted)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if !isReplacing && isAvailable {
                        Image(systemName: exercise.isSelected ? "checkmark.square.fill" : "square")
                            .font(.oneOff(20))
                            .foregroundStyle(
                                exercise.isSelected ? Color.statusDoneInk : Color.outlineControl
                            )
                    }
                }
                .opacity(isAvailable ? 1 : 0.45)
                .padding(.leading, Spacing.screen)
                .frame(minHeight: 64)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!isAvailable)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(!isReplacing && exercise.isSelected ? .isSelected : [])

            Button(action: onOpen) {
                Image(systemName: "info.circle")
                    .font(.oneOff(20))
                    .foregroundStyle(Color.onSurfaceMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.pickerAboutExercise(exercise.name))
            .padding(.trailing, Spacing.small)
        }
    }
}

#Preview {
    var state = ExercisePickerState()
    state.results = [
        PickerExercise(
            key: "barbell_bench_press", name: "Bench Press (Barbell)", primary: .chest,
            equipment: .barbell, isSelected: true
        ),
        PickerExercise(key: "push_up", name: "Push Up", primary: .chest, equipment: .none, isInWorkout: true),
        PickerExercise(key: "plank", name: "Plank", primary: .abdominals, equipment: .none)
    ]
    state.selected = ["barbell_bench_press"]
    return ExercisePickerContent(state: state)
}
