import SwiftUI

// The workout being logged. Laid out the way a lifter reads it between sets:
// the day's name and Finish at the top, how long and how much under it, then
// nothing but the movements and their sets. Ticking a set starts its rest at
// the bottom; nothing else is started by hand.
struct RoutineDetailView: View {

    // Owned here: a destination's body is rebuilt more than once, and a model
    // built alongside it would throw away the routine it had just read.
    @State private var model: RoutineDetailModel
    @Environment(\.scenePhase) private var scenePhase
    private let dependencies: AppDependencies
    private let onBack: () -> Void
    private let onDayCompleted: (Int, Int) -> Void
    private let onWeekCompleted: (Int, Int) -> Void
    private let onSessionSaved: (SessionSavedEvent) -> Void
    private let onAdjust: (DirectReason, UUID?) -> Void
    private let onUndone: (String) -> Void
    @Binding private var returningFromAdjustment: AdjustmentReturn?
    @Binding private var howToRequest: String?

    init(
        dependencies: AppDependencies,
        dayNumber: Int,
        weekNumber: Int?,
        returningFromAdjustment: Binding<AdjustmentReturn?> = .constant(nil),
        howToRequest: Binding<String?> = .constant(nil),
        onBack: @escaping () -> Void = {},
        onDayCompleted: @escaping (Int, Int) -> Void = { _, _ in },
        onWeekCompleted: @escaping (Int, Int) -> Void = { _, _ in },
        onSessionSaved: @escaping (SessionSavedEvent) -> Void = { _ in },
        onAdjust: @escaping (DirectReason, UUID?) -> Void = { _, _ in },
        onUndone: @escaping (String) -> Void = { _ in },
        // Handed in only by a test that has to hold the same model the screen
        // reads, the way the Android route takes its view model.
        model: RoutineDetailModel? = nil
    ) {
        _model = State(
            initialValue: model ?? RoutineDetailModel(
                dependencies: dependencies, dayNumber: dayNumber, weekNumber: weekNumber
            )
        )
        self.dependencies = dependencies
        _returningFromAdjustment = returningFromAdjustment
        _howToRequest = howToRequest
        self.onBack = onBack
        self.onDayCompleted = onDayCompleted
        self.onWeekCompleted = onWeekCompleted
        self.onSessionSaved = onSessionSaved
        self.onAdjust = onAdjust
        self.onUndone = onUndone
    }

    // Only the transition counts, so opening a finished routine is not
    // finishing it: nil means nothing loaded has been seen yet, and the first
    // loaded state only primes.
    @State private var wasComplete: Bool?
    @State private var askToFinish = false
    @State private var askToDiscard = false
    // Pushed once the sheet has finished dismissing, the earliest point a push
    // survives.
    @State private var pendingReason: DirectReason?

    private var state: RoutineDetailState { model.state }
    private var routine: RoutineUi { state.routine }
    private var finishedEarly: Bool { state.outcome?.finishKind == .partial }
    private var isWritable: Bool { state.isLoaded && !state.isReadOnly }

    var body: some View {
        routineScreen
            .onChange(of: model.pendingSavedEvent) { _, event in
                guard let event else { return }
                model.consumeSavedEvent()
                onSessionSaved(event)
            }
            // Leaving the adjust flow brings back a different day, so the stored
            // one is read again rather than trusted.
            .onChange(of: returningFromAdjustment) { _, returned in
                guard let returned else { return }
                returningFromAdjustment = nil
                model.load()
                switch returned {
                case .reload: break
                case .finishEarly: finish()
                case .guide: model.openExercisePicker()
                }
            }
            .onChange(of: howToRequest) { _, requested in
                guard let requested else { return }
                howToRequest = nil
                model.showHowTo(key: requested)
            }
            // A day left open across midnight can belong to a week that has
            // ended by the time it is looked at again.
            .onDayChange { model.load() }
            .onAppear { model.screenCameBack(restOver: TimerAlert.restOver) }
            .onDisappear { model.screenWentAway() }
            // The phone locking and another app opening are leaving too, though
            // the screen itself goes nowhere.
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background: model.appWentAway()
                case .active: model.appCameBack(restOver: TimerAlert.restOver)
                default: break
                }
            }
    }

    private var routineScreen: some View {
        VStack(spacing: 0) {
            TopBar(onBack: onBack, title: state.isLoaded ? routine.title.uppercased() : nil) {
                if isWritable && !routine.isComplete {
                    finishButton
                }
            }
            if state.isLoaded {
                WorkoutStatsStrip(
                    session: state.session,
                    volumeKg: routine.volumeKg,
                    ticked: routine.tickedSetCount,
                    planned: routine.plannedSetCount,
                    units: state.unitSystem
                )
                content
            } else {
                Spacer()
            }
        }
        .background(Color.surfacePage)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard !model.state.isLoaded else { return }
            model.load()
        }
        .onChange(of: CompletionKey(state), initial: true) { _, _ in
            // Keyed on loading too: on iOS 26 the initial call lands before the
            // routine loads, so nothing would prime. Read live rather than from
            // the change, which can carry the value it was scheduled with.
            let current = model.state
            guard current.isLoaded, !current.isReadOnly else { return }
            let isComplete = current.routine.isComplete
            let previous = wasComplete
            wasComplete = isComplete
            // A session closed as finished early is not celebrated again by
            // ticking a box it left open.
            guard previous == false, isComplete, !finishedEarly else { return }

            if state.completesTheWeek {
                onWeekCompleted(state.weekNumber, state.dayNumber)
            } else {
                onDayCompleted(state.dayNumber, state.weekNumber)
            }
        }
        .sheet(isPresented: adjustSheet, onDismiss: openPendingAdjust) {
            AdjustTodaySheet(
                dayTitle: routine.title,
                exercises: routine.exercises.map(\.name),
                startOnExercises: state.isPickingExercise,
                onChoose: { reason in
                    pendingReason = reason
                    model.dismissAdjustSheet()
                },
                onShowHowTo: { model.showHowTo(at: $0) },
                onDismiss: model.dismissAdjustSheet
            )
        }
        .sheet(item: detail) { opened in
            ExerciseDetailScreen(
                exerciseKey: opened.key,
                onBack: model.dismissDetail,
                isReading: true
            )
            .environment(dependencies)
        }
        .confirmationDialog(
            L10n.finishUntickedTitle(routine.untickedSetCount),
            isPresented: $askToFinish,
            titleVisibility: .visible
        ) {
            Button(L10n.finishLogAsPrescribed) { model.completeRoutine() }
            // A day already saved as finished early has nothing more to save
            // that way; what is left is finishing it in full. With nothing
            // ticked it saves the day as skipped, which is what stopping
            // because something hurts asks for.
            if !finishedEarly {
                Button(L10n.finishSaveTicked) { model.finishEarly() }
            }
            Button(L10n.keepTraining, role: .cancel) {}
        } message: {
            Text(L10n.finishUntickedMessage)
        }
        .alert(L10n.finishEarlyFailed, isPresented: saveFailed) {
            // After the alert has gone, so a second failure can raise it again.
            Button(L10n.tryAgain) { Task { model.finishEarly() } }
            Button(L10n.cancel, role: .cancel) {}
        }
        .alert(L10n.discardWorkoutTitle, isPresented: $askToDiscard) {
            Button(L10n.discard, role: .destructive) { model.clearProgress() }
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(L10n.discardWorkoutMessage)
        }
    }

    private var finishButton: some View {
        Button(action: finish) {
            Text(L10n.finish)
                .font(.labelLarge)
                .foregroundStyle(Color.onBrand)
                .padding(.horizontal, Spacing.card)
                .frame(minHeight: 36)
                .background(Color.brandLarge, in: Capsule())
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.trailing, Spacing.tight)
    }

    // With every set ticked there is nothing to ask: finishing is logging the
    // day. Otherwise the sets left are either done as prescribed or not done.
    private func finish() {
        guard isWritable else { return }
        if routine.untickedSetCount == 0 {
            model.completeRoutine()
        } else {
            askToFinish = true
        }
    }

    private var adjustSheet: Binding<Bool> {
        Binding(
            get: { state.isShowingAdjustSheet },
            set: { if !$0 { model.dismissAdjustSheet() } }
        )
    }

    private var detail: Binding<OpenedExercise?> {
        Binding(
            get: { state.detailKey.map(OpenedExercise.init) },
            set: { if $0 == nil { model.dismissDetail() } }
        )
    }

    private var saveFailed: Binding<Bool> {
        Binding(
            get: { state.saveFailed },
            set: { if !$0 { model.dismissSaveFailure() } }
        )
    }

    private func openPendingAdjust() {
        guard let reason = pendingReason else { return }
        pendingReason = nil
        onAdjust(reason, nil)
    }

    private var content: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    finishedEarlyBanner
                    adjustedBanner
                    undoNote
                    adjustRow
                    estimateNote
                    exercises
                    discardButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.screen)
                .dismissesKeyboardOnTap()
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let rest = state.rest {
                    RestBar(
                        rest: rest,
                        onTakeTime: model.shortenRest,
                        onAddTime: model.extendRest,
                        onSkip: model.skipRest
                    )
                }
            }
            .onChange(of: state.scrollToPosition) { _, position in
                guard let position else { return }
                withAnimation { scroll.scrollTo(position, anchor: .top) }
                model.scrolled()
            }
        }
    }

    @ViewBuilder
    private var adjustedBanner: some View {
        if let banner = state.adjustedBanner {
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.adjustedForToday)
                    .font(.sectionTitle)
                    .foregroundStyle(Color.onSurface)
                Text(banner.message)
                    .font(.body14)
                    .foregroundStyle(Color.onSurface)
                    // Applying or undoing changes this line and nothing else
                    // moves, so without this a screen reader never hears that
                    // the day changed.
                    .accessibilityAddTraits(.updatesFrequently)
                if !state.isReadOnly, state.outcome?.finishKind != .full {
                    Button(L10n.undoAdjustment) {
                        if let cycleID = model.undoAdjustment() { onUndone(cycleID) }
                    }
                    .font(.sectionTitle)
                    .foregroundStyle(Color.brandStrong)
                    .frame(minHeight: ComponentHeight.medium)
                    .padding(.top, Spacing.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.card)
            .padding(.vertical, 12)
            .background(Color.surfaceSunken, in: .rect(cornerRadius: CornerRadius.small))
            .padding(.bottom, Spacing.section)
        }
    }

    @ViewBuilder
    private var undoNote: some View {
        if let kept = state.undoKeptSets {
            Text(L10n.undoKeptLogged(kept))
                .font(.body14)
                .foregroundStyle(Color.onSurfaceMuted)
                .padding(.bottom, Spacing.section)
        }
    }

    @ViewBuilder
    private var adjustRow: some View {
        if state.hasRemainingWork {
            OptionRow(
                title: L10n.adjustToday,
                description: L10n.adjustTodayHint,
                action: model.openAdjustSheet
            )
            .padding(.bottom, Spacing.section)
        }
    }

    // Said once for the day rather than under every movement it is true of.
    @ViewBuilder
    private var estimateNote: some View {
        if !state.isReadOnly && routine.exercises.contains(where: \.isEstimated) {
            Text(L10n.estimatedWeightNote)
                .font(.body12)
                .foregroundStyle(Color.onSurfaceMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Spacing.section)
        }
    }

    @ViewBuilder
    private var finishedEarlyBanner: some View {
        if finishedEarly {
            Text(
                L10n.finishedEarlySummaryFormat(
                    routine.performedExerciseCount, routine.plannedExerciseCount
                )
            )
            .font(.body14)
            .foregroundStyle(Color.onSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.card)
            .padding(.vertical, 12)
            .background(Color.surfaceSunken, in: .rect(cornerRadius: CornerRadius.small))
            .padding(.bottom, Spacing.section)
        }
    }

    private var exercises: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            ForEach(routine.exercises) { exercise in
                ExerciseBlock(
                    exercise: exercise,
                    units: state.unitSystem,
                    isReadOnly: state.isReadOnly,
                    offersAlternative: state.hasRemainingWork && exercise.exerciseID != nil
                        && exercise.sets.contains { !$0.isCompleted },
                    onOpen: { model.showHowTo(at: exercise.position) },
                    onAlternative: {
                        if let id = exercise.exerciseID { onAdjust(.equipment, id) }
                    },
                    onRestChange: { model.setRest($0, at: exercise.position) },
                    onSetChanged: { model.update($0, at: exercise.position) },
                    onAddSet: { model.addSet(at: exercise.position) },
                    onDeleteSet: { model.deleteSet(numbered: $0.setNumber, at: exercise.position) }
                )
                .id(exercise.position)
            }
        }
    }

    // Nothing to discard until something was done.
    @ViewBuilder
    private var discardButton: some View {
        if isWritable && routine.hasProgress {
            Button { askToDiscard = true } label: {
                Text(L10n.discardWorkout)
                    .font(.labelLarge)
                    .foregroundStyle(Color.dangerInk)
                    .frame(maxWidth: .infinity, minHeight: ComponentHeight.medium)
                    .background(Color.surfaceControl, in: .rect(cornerRadius: CornerRadius.medium))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.top, Spacing.large)
        }
    }
}

// The exercise page open over the workout, named by the movement's key.
private struct OpenedExercise: Identifiable {
    let key: String
    var id: String { key }
}

private struct CompletionKey: Equatable {
    let isLoaded: Bool
    let isComplete: Bool

    init(_ state: RoutineDetailState) {
        isLoaded = state.isLoaded
        isComplete = state.routine.isComplete
    }
}
