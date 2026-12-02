import Charts
import SwiftUI

enum ExerciseOffer {
    case add
    case replace
}

// Owns its model for as long as it is on screen, for the same reason the
// picker does: built by the caller it would be read again on every redraw.
struct ExerciseDetailScreen: View {

    @Environment(AppDependencies.self) private var dependencies

    let exerciseKey: String
    var offer: ExerciseOffer?
    var onAccept: () -> Void = {}
    var onEdit: () -> Void = {}
    var onDeleted: () -> Void = {}
    var onBack: () -> Void = {}
    // Counts the changes made to it from the form, so the page reads it again.
    var edits = 0
    // Opened over a workout to read how a movement is done: nothing on it is
    // changed from there, and it closes rather than going back.
    var isReading = false

    @State private var model: ExerciseDetailModel?

    var body: some View {
        Group {
            if let model {
                ExerciseDetailView(
                    state: model.state, offer: offer, onAccept: onAccept, onEdit: onEdit,
                    onDelete: { if model.delete() { onDeleted() } },
                    onBack: onBack,
                    isReading: isReading
                )
            } else {
                Color.surfacePage.ignoresSafeArea()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if model == nil {
                model = ExerciseDetailModel(dependencies: dependencies, exerciseKey: exerciseKey)
            }
        }
        .onChange(of: edits) { model?.reload() }
    }
}

struct ExerciseDetailView: View {

    let state: ExerciseDetailState
    // What the button at the bottom does, or nil when the page was opened only
    // to read: on a movement already in the workout there is nothing to add.
    var offer: ExerciseOffer?
    var onAccept: () -> Void = {}
    var onEdit: () -> Void = {}
    var onDelete: () -> Void = {}
    var onBack: () -> Void = {}
    var isReading = false

    @State private var askToDelete = false
    @State private var showsHistory = false
    @State private var showsVideo = false
    @ScaledMetric(relativeTo: .subheadline) private var primarySize = TextRole.labelMedium.size

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: onBack, closeInsteadOfBack: isReading)
            ScreenContent { page }
        }
        .background(Color.surfacePage)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let offer {
                PrimaryButton(
                    title: offer == .add ? L10n.exerciseAddToWorkout : L10n.exerciseUseInstead,
                    action: onAccept
                )
                .padding(Spacing.large)
                .pinnedBar()
            }
        }
        .alert(L10n.ownDeleteTitle(state.name), isPresented: $askToDelete) {
            Button(L10n.ownDelete, role: .destructive, action: onDelete)
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(L10n.ownDeleteMessage)
        }
    }

    @ViewBuilder
    private var page: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(state.name.uppercased())
                .font(.screenTitle)
                .foregroundStyle(Color.onSurface)
                .accessibilityAddTraits(.isHeader)

            about

            // One of their own has no how-to to switch to, so there is no
            // switch: what they have done with it is the page.
            if state.isOwn {
                Text(L10n.ownNoHowTo)
                    .font(.body14)
                    .foregroundStyle(Color.onSurfaceMuted)
                history
                // Still on their list, it is still theirs to change or to take
                // off it. A deleted one is only its history.
                if state.canChange && !isReading {
                    PrimaryButton(title: L10n.ownEdit, isPrimary: false, action: onEdit)
                    QuietAction(title: L10n.ownDelete) { askToDelete = true }
                }
            } else {
                tabs
            }
        }
    }

    @ViewBuilder
    private var tabs: some View {
        Group {
            HStack(spacing: Spacing.tight) {
                ToggleChip(
                    text: L10n.exerciseTabHowTo, isSelected: !showsHistory,
                    height: ComponentHeight.field, fillsWidth: true
                ) { showsHistory = false }
                ToggleChip(
                    text: L10n.exerciseTabHistory, isSelected: showsHistory,
                    height: ComponentHeight.field, fillsWidth: true
                ) { showsHistory = true }
            }

            if showsHistory { history } else { howTo }
        }
    }

    @ViewBuilder
    private var about: some View {
        VStack(alignment: .leading, spacing: Spacing.extraSmall) {
            if let primary = state.primary {
                Text(MuscleLine.text(
                    primary: primary.displayText,
                    secondary: state.secondary.map(\.displayText),
                    primaryFont: TextRole.labelMedium.font(at: primarySize),
                    primaryColor: .onSurface
                ))
                .font(.body12)
                .foregroundStyle(Color.onSurfaceMuted)
            }
            if !state.summary.isEmpty {
                Text(state.summary)
                    .font(.body14)
                    .foregroundStyle(Color.onSurface)
            }
            if !state.cautions.isEmpty {
                Text(L10n.cautionTitle)
                    .font(.labelMedium)
                    .foregroundStyle(Color.dangerInk)
                ForEach(state.cautions, id: \.self) { injury in
                    Text(injury.cautionText)
                        .font(.body12)
                        .foregroundStyle(Color.dangerInk)
                }
            }
        }
    }

    @ViewBuilder
    private var howTo: some View {
        if state.steps.isEmpty && state.videoURL == nil {
            Text(L10n.exerciseNoHowTo)
                .font(.body16)
                .foregroundStyle(Color.onSurfaceMuted)
        } else {
            // Numbered here rather than in the data, as on the session screen:
            // the catalog stores the step, not its position.
            VStack(alignment: .leading, spacing: Spacing.tight) {
                ForEach(Array(state.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text("\(index + 1)")
                            .font(.sectionTitle)
                            .foregroundStyle(Color.onSurfaceMuted)
                            .frame(width: 28, alignment: .leading)
                        Text(step)
                            .font(.body16)
                            .foregroundStyle(Color.onSurface)
                    }
                }
            }
            // Behind a tap, as everywhere: the tutorial is the one thing on
            // this page that reaches for the network, and nothing does that
            // unasked.
            if let video = YouTubeVideo.from(state.videoURL) {
                VideoTutorial(video: video, isExpanded: showsVideo) { showsVideo.toggle() }
            }
        }
    }

    @ViewBuilder
    private var history: some View {
        if state.sessions.isEmpty {
            Text(L10n.exerciseNoHistory)
                .font(.body16)
                .foregroundStyle(Color.onSurfaceMuted)
        } else {
            records
            // One session is a point, not a trend, and a chart of one would
            // draw a dot and call it progress.
            if state.chart.count > 1 { chart }

            Text(L10n.exerciseSessions)
                .font(.sectionTitle)
                .foregroundStyle(Color.onSurface)
                .accessibilityAddTraits(.isHeader)
            ForEach(state.sessions) { session in
                VStack(alignment: .leading, spacing: Spacing.extraSmall) {
                    Text(session.title)
                        .font(.sectionTitle)
                        .foregroundStyle(Color.onSurface)
                    Text(WorkoutDateFormatter.fullDate(session.date))
                        .font(.body12)
                        .foregroundStyle(Color.onSurfaceMuted)
                    ForEach(session.sets, id: \.setNumber) { set in
                        HStack(spacing: 0) {
                            Text("\(set.setNumber)")
                                .font(.labelLarge)
                                .foregroundStyle(Color.onSurfaceMuted)
                                .frame(width: 28, alignment: .leading)
                            Text(written(set))
                                .font(.body16)
                                .foregroundStyle(Color.onSurface)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.card)
                .overlay {
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .strokeBorder(Color.outlineControl, lineWidth: 1)
                }
            }
        }
    }

    private var recordRows: [(String, String)] {
        var rows: [(String, String)] = []
        if let heaviest = state.records.heaviest { rows.append((L10n.recordHeaviest, written(heaviest))) }
        if let single = state.records.estimatedOneRepMaxKg {
            rows.append((L10n.recordOneRepMax, weight(single)))
        }
        if let biggest = state.records.biggest { rows.append((L10n.recordBestSet, written(biggest))) }
        // Reps are the record only where there is no load to be one.
        if state.measure == .reps, let reps = state.records.mostReps {
            rows.append((L10n.recordMostReps, L10n.repsCount(reps)))
        }
        if state.measure == .duration, let seconds = state.records.longestSeconds {
            rows.append((L10n.recordLongest, SetFormatting.seconds(seconds)))
        }
        return rows
    }

    @ViewBuilder
    private var records: some View {
        if !recordRows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.exerciseRecords)
                    .font(.sectionTitle)
                    .foregroundStyle(Color.onSurface)
                    .accessibilityAddTraits(.isHeader)
                ForEach(recordRows, id: \.0) { label, value in
                    HStack(spacing: Spacing.tight) {
                        Text(label)
                            .font(.body16)
                            .foregroundStyle(Color.onSurfaceMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(value)
                            .font(.sectionTitle)
                            .foregroundStyle(Color.onSurface)
                    }
                    .padding(.vertical, Spacing.tight)
                    Rectangle().fill(Color.surfaceSunken).frame(height: 1)
                }
            }
        }
    }

    // The best of each session, oldest on the left.
    private var chart: some View {
        VStack(alignment: .leading, spacing: Spacing.extraSmall) {
            Text(chartTitle)
                .font(.sectionTitle)
                .foregroundStyle(Color.onSurface)
                .accessibilityAddTraits(.isHeader)
            Chart(Array(state.chart.enumerated()), id: \.offset) { _, point in
                LineMark(x: .value("", point.date), y: .value("", point.value))
                    .foregroundStyle(Color.brandLarge)
                PointMark(x: .value("", point.date), y: .value("", point.value))
                    .foregroundStyle(Color.brandLarge)
            }
            // A flat line sits inside the frame rather than on its floor,
            // where it would read as zero.
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 160)
            .accessibilityElement()
            .accessibilityLabel(L10n.exerciseChartDescription(
                state.chart.count,
                chartValue(state.chart.first?.value ?? 0),
                chartValue(state.chart.last?.value ?? 0)
            ))
        }
    }

    private var chartTitle: String {
        switch state.measure {
        case .weightAndReps: L10n.exerciseChartWeight
        case .reps: L10n.exerciseChartReps
        case .duration: L10n.exerciseChartTime
        }
    }

    private func chartValue(_ value: Double) -> String {
        switch state.measure {
        case .weightAndReps: weight(value)
        case .reps: L10n.repsCount(Int(value))
        case .duration: SetFormatting.seconds(Int(value))
        }
    }

    private func weight(_ kilograms: Double) -> String {
        L10n.weightWithUnitFormat(
            SetFormatting.weight(kilograms, in: state.units),
            state.units == .imperial ? L10n.weightColumnLbs : L10n.weightColumn
        )
    }

    // A set as it would be said aloud: the load and the reps, the reps alone,
    // or how long it was held.
    private func written(_ set: PerformedSet) -> String {
        if let load = set.weightKg, load > 0, let reps = set.reps {
            return L10n.setLoadTimesRepsFormat(weight(load), reps)
        }
        if let reps = set.reps { return L10n.repsCount(reps) }
        if let seconds = set.seconds { return SetFormatting.seconds(seconds) }
        return ""
    }
}

#Preview {
    var state = ExerciseDetailState()
    state.name = "Bench Press (Barbell)"
    state.measure = .weightAndReps
    state.primary = .chest
    state.secondary = [.shoulders, .triceps]
    state.summary = "The barbell press. Keep your shoulder blades pinned."
    state.steps = ["Lie on the bench.", "Lower the bar to your chest.", "Press it back up."]
    return ExerciseDetailView(state: state, offer: .add)
}
