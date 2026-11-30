import SwiftUI

// Owns its model for as long as it is on screen, as the picker does.
struct OwnExerciseScreen: View {

    @Environment(AppDependencies.self) private var dependencies

    let name: String
    var onCreated: (String) -> Void = { _ in }
    var onBack: () -> Void = {}

    @State private var model: OwnExerciseModel?

    var body: some View {
        Group {
            if let model {
                OwnExerciseView(
                    state: model.state,
                    onName: model.name,
                    onEquipment: model.equipment,
                    onMuscle: model.muscle,
                    onMeasure: model.measure,
                    onSave: { if let key = model.save() { onCreated(key) } },
                    onBack: onBack
                )
            } else {
                Color.surfacePage.ignoresSafeArea()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if model == nil { model = OwnExerciseModel(dependencies: dependencies, name: name) }
        }
    }
}

// Four questions and nothing else: what it is called, what it needs, what it
// trains, and how a set of it is counted. Each is asked the way the app
// already asks it elsewhere, so nothing here has to be learned.
struct OwnExerciseView: View {

    let state: OwnExerciseState
    var onName: (String) -> Void = { _ in }
    var onEquipment: (Equipment) -> Void = { _ in }
    var onMuscle: (MuscleGroup) -> Void = { _ in }
    var onMeasure: (ExerciseMeasure) -> Void = { _ in }
    var onSave: () -> Void = {}
    var onBack: () -> Void = {}

    private var form: OwnExerciseForm { state.form }

    var body: some View {
        ScreenScaffold(onBack: onBack) {
            PrimaryButton(title: L10n.ownCreate, isEnabled: state.canBeSaved, action: onSave)
        } content: {
            ScreenContent { questions }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private var questions: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(L10n.ownTitleNew)
                .font(.screenTitle)
                .foregroundStyle(Color.onSurface)
                .accessibilityAddTraits(.isHeader)

            question(L10n.ownNameLabel) {
                AppTextField(
                    placeholder: L10n.ownNamePlaceholder,
                    text: Binding(get: { form.name }, set: onName)
                )
                FieldError(message: state.nameIsTaken ? L10n.ownNameTaken : nil)
            }

            question(L10n.ownEquipmentLabel) {
                EquipmentChoiceGrid(
                    options: Equipment.allCases.map { ($0, $0.displayName) },
                    isSelected: { $0 == form.equipment },
                    onTap: onEquipment
                )
            }

            question(L10n.ownMuscleLabel) {
                ForEach(MuscleSections.all, id: \.0) { heading, muscles in
                    Text(heading)
                        .font(.labelMedium)
                        .foregroundStyle(Color.onSurfaceMuted)
                    ForEach(Array(stride(from: 0, to: muscles.count, by: 2)), id: \.self) { start in
                        HStack(spacing: Spacing.tight) {
                            ForEach(muscles[start..<min(start + 2, muscles.count)], id: \.self) { muscle in
                                ToggleChip(
                                    text: muscle.displayText,
                                    isSelected: muscle == form.primary,
                                    height: ComponentHeight.medium,
                                    horizontalPadding: Spacing.tight,
                                    fillsWidth: true
                                ) {
                                    onMuscle(muscle)
                                }
                            }
                            if start + 1 >= muscles.count {
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }

            question(L10n.ownMeasureLabel) {
                ForEach(Self.measures, id: \.0) { measure, label in
                    ToggleChip(
                        text: label,
                        isSelected: measure == form.measure,
                        height: ComponentHeight.medium,
                        horizontalPadding: Spacing.tight,
                        fillsWidth: true
                    ) {
                        onMeasure(measure)
                    }
                }
            }
        }
    }

    private func question(_ label: String, @ViewBuilder answer: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(label)
                .font(.labelLarge)
                .foregroundStyle(Color.onSurface)
                .accessibilityAddTraits(.isHeader)
            answer()
        }
    }

    private static var measures: [(ExerciseMeasure, String)] {
        [
            (.weightAndReps, L10n.ownMeasureWeight),
            (.reps, L10n.ownMeasureReps),
            (.duration, L10n.ownMeasureTime)
        ]
    }
}

#Preview {
    var state = OwnExerciseState()
    state.form = OwnExerciseForm(
        name: "Landmine twist", equipment: .barbell, primary: .abdominals, measure: .weightAndReps
    )
    return OwnExerciseView(state: state)
}
