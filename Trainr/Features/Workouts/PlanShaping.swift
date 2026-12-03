import SwiftUI

// What can be done to one workout as part of the plan. Each is nil when it
// cannot go ahead: a finished workout offers a copy and nothing that would
// change it.
struct DayMenuActions {
    var onEdit: (() -> Void)?
    var onDuplicate: (() -> Void)?
    var onDelete: (() -> Void)?

    var isEmpty: Bool { onEdit == nil && onDuplicate == nil && onDelete == nil }
}

struct DayMenu: View {
    let label: String
    let tint: Color
    let actions: DayMenuActions

    // The whole target is the button's own: the card behind is tappable too,
    // and a touch meant for this must never open the workout instead.
    static let reservedWidth: CGFloat = 36

    var body: some View {
        Menu {
            if let onEdit = actions.onEdit {
                Button(L10n.planEditWorkout, action: onEdit)
            }
            if let onDuplicate = actions.onDuplicate {
                Button(L10n.planDuplicateWorkout, action: onDuplicate)
            }
            if let onDelete = actions.onDelete {
                Button(L10n.planDeleteWorkout, role: .destructive, action: onDelete)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.oneOff(18, .semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(label)
    }
}

// Only days that can take a workout are listed, each by its name and its date:
// the question is never answered with "that day is taken".
struct PickDaySheet: View {
    let title: String
    let freeDays: [FreeDay]
    let onPick: (Int) -> Void
    let onCancel: () -> Void

    @State private var content: CGFloat?
    @State private var inset: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(title)
                    .font(.screenTitle)
                    .foregroundStyle(Color.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.planPickDayHint)
                    .font(.body14)
                    .foregroundStyle(Color.onSurfaceMuted)
                ForEach(freeDays) { day in
                    OptionRow(
                        title: WorkoutDateFormatter.weekday(day.date),
                        description: WorkoutDateFormatter.mediumDate(day.date)
                    ) {
                        onPick(day.dayNumber)
                    }
                }
                QuietAction(title: L10n.cancel, action: onCancel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.large)
            .padding(.top, Spacing.large)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { content = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset = $0 }
        .presentationDetents([content.map { .height($0 + inset) } ?? .medium])
        .presentationBackground(Color.surfaceCard)
        .presentationDragIndicator(.visible)
    }
}

// Every sheet, cover and question that shaping the week by hand raises, kept
// together so the plan screen states what it shows and this states what
// happens when something on it is changed.
struct PlanShaping: ViewModifier {
    let state: WeeklyPlanState
    @Binding var editing: EditTarget?
    @Binding var isAddingWorkout: Bool
    @Binding var showBuildMyOwn: Bool
    @Binding var dayToDuplicate: WeeklyPlanDay?
    @Binding var dayToDelete: WeeklyPlanDay?
    @Binding var adjustedDayToEdit: WeeklyPlanDay?
    let onDuplicate: (UUID, Int) -> Void
    let onDelete: (UUID) -> Void
    let onBuildMyOwn: () -> Void
    let onEdited: () -> Void

    // Opened once the sheet that chose the day has finished going away: a
    // cover presented while a sheet is still leaving is dropped.
    @State private var pendingAdd: Int?

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $editing, onDismiss: onEdited) { target in
                WorkoutEditorFlow(target: target)
            }
            .sheet(isPresented: $isAddingWorkout, onDismiss: openPendingAdd) {
                PickDaySheet(
                    title: L10n.planPickDayAddTitle,
                    freeDays: state.freeDays,
                    onPick: {
                        pendingAdd = $0
                        isAddingWorkout = false
                    },
                    onCancel: { isAddingWorkout = false }
                )
            }
            .sheet(item: $dayToDuplicate) { source in
                PickDaySheet(
                    title: L10n.planPickDayDuplicateTitle(source.day.title),
                    freeDays: state.freeDays,
                    onPick: {
                        dayToDuplicate = nil
                        onDuplicate(source.day.id, $0)
                    },
                    onCancel: { dayToDuplicate = nil }
                )
            }
            .alert(
                L10n.planDeleteTitle,
                isPresented: Binding(get: { dayToDelete != nil }, set: { if !$0 { dayToDelete = nil } }),
                presenting: dayToDelete
            ) { target in
                Button(L10n.planDeleteConfirm, role: .destructive) { onDelete(target.day.id) }
                Button(L10n.cancel, role: .cancel) {}
            } message: { target in
                Text(L10n.planDeleteMessage(target.day.title))
            }
            // Today's adjustment hides part of the workout. The editor shows
            // all of it, so the adjustment goes first, and the client is told
            // before it does.
            .alert(
                L10n.planEditAdjustedTitle,
                isPresented: Binding(
                    get: { adjustedDayToEdit != nil }, set: { if !$0 { adjustedDayToEdit = nil } }
                ),
                presenting: adjustedDayToEdit
            ) { target in
                Button(L10n.planEditAdjustedConfirm) {
                    editing = EditTarget(dayID: target.day.id, dayNumber: target.day.dayNumber)
                }
                Button(L10n.cancel, role: .cancel) {}
            } message: { _ in
                Text(L10n.planEditAdjustedMessage)
            }
            .alert(L10n.planBuildOwnTitle, isPresented: $showBuildMyOwn) {
                Button(L10n.planBuildOwnConfirm, role: .destructive, action: onBuildMyOwn)
                Button(L10n.cancel, role: .cancel) {}
            } message: {
                Text(L10n.planBuildOwnMessage(state.untrainedDays.count))
            }
    }

    private func openPendingAdd() {
        guard let dayNumber = pendingAdd else { return }
        pendingAdd = nil
        editing = EditTarget(dayID: nil, dayNumber: dayNumber)
    }
}

// With no plan at all there are two ways on: a week the app writes, or an
// empty one to fill. The second asks for nothing.
struct NoPlanYet: View {
    let onCreatePlan: () -> Void
    let onStartOwnWeek: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Text(L10n.noPlanTitle)
                .font(.screenTitle)
                .foregroundStyle(Color.onSurface)
                .multilineTextAlignment(.center)
            Spacer().frame(height: Spacing.small)
            Text(L10n.noPlanMessage)
                .font(.body16)
                .foregroundStyle(Color.onSurfaceMuted)
                .multilineTextAlignment(.center)
            Spacer().frame(height: Spacing.sectionGap)
            PrimaryButton(title: L10n.createMyPlan, action: onCreatePlan)
            Spacer().frame(height: Spacing.small)
            QuietAction(title: L10n.planBuildOwn, action: onStartOwnWeek)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Spacing.screen)
    }
}
