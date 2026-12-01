import SwiftUI

struct WeeklyPlanView: View {

    // Nothing is requested until the store has answered. A subscriber reads as
    // not Pro for the whole of that gap, so the banner they pay to be rid of
    // would be fetched and drawn before the answer landed. A read that failed
    // leaves this false for the rest of the launch, like one that never came:
    // an impression nobody serves costs less than showing a subscriber the one
    // thing Pro removes.
    static func showsAd(canShowAds: Bool, hasRead: Bool, isPro: Bool) -> Bool {
        canShowAds && hasRead && !isPro
    }

    @Environment(AppearancePreference.self) private var appearance
    @Environment(Entitlements.self) private var entitlements
    @Environment(Ads.self) private var ads
    // Owned here, so a screen rebuilt around it keeps the week it read.
    @State private var model: WeeklyPlanModel
    private let versionName: String
    private let buildNumber: Int
    private let onDayTap: (WorkoutDay) -> Void
    private let onTrackProgress: () -> Void
    private let onStartWorkout: (WorkoutDay) -> Void
    private let onLeavePlanConfirmed: () -> Void
    // Asked at the tap: a confirmation that threatens to erase everything must
    // never be raised for something that cannot go ahead.
    private let askBeforeNewPlan: (() -> Void) -> Void
    private let askBeforeRewritingWeek: (() -> Void) -> Void
    private let onUpdateProfile: () -> Void
    private let onOpenPro: () -> Void
    private let onStartNextWeek: () -> Void
    private let onRepeatWeek: () -> Void
    private let onStartOwnWeek: () -> Void
    private let onRegenerateWeek: () -> Void
    private let onCreatePlan: () -> Void
    // The limit already confirmed for today's weekday travels with the tap, so
    // the flow opens on that answer instead of asking for it again.
    private let onAdjustToday: (WorkoutDay, Int) -> Void
    private let onTrainingPreferences: () -> Void
    // Set only when a week was opened from Weekly Progress.
    private let onBack: (() -> Void)?

    init(
        dependencies: AppDependencies,
        weekNumber: Int? = nil,
        versionName: String = "",
        buildNumber: Int = 0,
        onDayTap: @escaping (WorkoutDay) -> Void = { _ in },
        onTrackProgress: @escaping () -> Void = {},
        onStartWorkout: @escaping (WorkoutDay) -> Void = { _ in },
        onLeavePlanConfirmed: @escaping () -> Void = {},
        askBeforeNewPlan: @escaping (() -> Void) -> Void = { $0() },
        askBeforeRewritingWeek: @escaping (() -> Void) -> Void = { $0() },
        onUpdateProfile: @escaping () -> Void = {},
        onOpenPro: @escaping () -> Void = {},
        onStartNextWeek: @escaping () -> Void = {},
        onRepeatWeek: @escaping () -> Void = {},
        onStartOwnWeek: @escaping () -> Void = {},
        onRegenerateWeek: @escaping () -> Void = {},
        onCreatePlan: @escaping () -> Void = {},
        onAdjustToday: @escaping (WorkoutDay, Int) -> Void = { _, _ in },
        onTrainingPreferences: @escaping () -> Void = {},
        onBack: (() -> Void)? = nil
    ) {
        _model = State(
            initialValue: WeeklyPlanModel(dependencies: dependencies, weekNumber: weekNumber)
        )
        self.versionName = versionName
        self.buildNumber = buildNumber
        self.onDayTap = onDayTap
        self.onTrackProgress = onTrackProgress
        self.onStartWorkout = onStartWorkout
        self.onLeavePlanConfirmed = onLeavePlanConfirmed
        self.askBeforeNewPlan = askBeforeNewPlan
        self.askBeforeRewritingWeek = askBeforeRewritingWeek
        self.onUpdateProfile = onUpdateProfile
        self.onOpenPro = onOpenPro
        self.onStartNextWeek = onStartNextWeek
        self.onRepeatWeek = onRepeatWeek
        self.onStartOwnWeek = onStartOwnWeek
        self.onRegenerateWeek = onRegenerateWeek
        self.onCreatePlan = onCreatePlan
        self.onAdjustToday = onAdjustToday
        self.onTrainingPreferences = onTrainingPreferences
        self.onBack = onBack
    }

    @State private var showLeaveDialog = false
    @State private var showRegenerateDialog = false
    @State private var showAbout = false
    @State private var editing: EditTarget?
    @State private var isAddingWorkout = false
    @State private var showBuildMyOwn = false
    @State private var dayToDuplicate: WeeklyPlanDay?
    @State private var dayToDelete: WeeklyPlanDay?
    @State private var adjustedDayToEdit: WeeklyPlanDay?

    private var state: WeeklyPlanState { model.state }

    // A week already behind you is a record: it keeps its order and offers none
    // of the actions that belong to the week being trained.
    private var isBrowsedWeek: Bool { state.hasPlan && !state.isCurrentWeek }

    // Distinct from isBrowsedWeek: that decides what may be done to a week's
    // contents, this what may be done to the plan as a whole.
    private var isHome: Bool { onBack == nil }

    // The plan is shaped on home and nowhere else: a week opened from Weekly
    // Progress is a record, whichever week it is.
    private var canShapePlan: Bool { isHome && state.isCurrentWeek }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: onBack) {
                if isHome {
                    profileMenu
                }
            }

            if state.hasLoaded {
                if state.hasPlan {
                    plan
                } else {
                    noPlanYet
                }
            } else {
                Spacer()
            }
        }
        .background(Color.surfacePage)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { model.refresh() }
        // The date is what ends the week, and it can change under a screen
        // nobody has left.
        .onDayChange { model.refresh() }
        .sheet(isPresented: $showAbout) {
            AboutView(versionName: versionName, buildNumber: buildNumber)
        }
        .alert(L10n.regenerateWeekTitle, isPresented: $showRegenerateDialog) {
            Button(L10n.regenerateWeekConfirm, role: .destructive, action: onRegenerateWeek)
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(L10n.regenerateWeekMessageTrained(loggedWorkouts, state.days.count))
        }
        // Not destructive on purpose, unlike the dialog above: leaving the plan
        // asks the same question the app opened with.
        .alert(L10n.leavePlanTitle, isPresented: $showLeaveDialog) {
            Button(L10n.leavePlanConfirm, action: onLeavePlanConfirmed)
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(L10n.leavePlanMessage)
        }
        .modifier(PlanShaping(
            state: state,
            editing: $editing,
            isAddingWorkout: $isAddingWorkout,
            showBuildMyOwn: $showBuildMyOwn,
            dayToDuplicate: $dayToDuplicate,
            dayToDelete: $dayToDelete,
            adjustedDayToEdit: $adjustedDayToEdit,
            onDuplicate: model.duplicateDay,
            onDelete: model.deleteDay,
            onBuildMyOwn: model.buildMyOwnWeek,
            // The cover comes down over a plan that was read before the edit.
            onEdited: model.refresh
        ))
    }

    // A copy needs somewhere to go and something to be a copy of. Each entry
    // is there only when it can go ahead, so nothing in the menu ever answers
    // with a refusal.
    private func menu(for planDay: WeeklyPlanDay) -> DayMenuActions? {
        guard canShapePlan else { return nil }
        let actions = DayMenuActions(
            onEdit: planDay.isFrozen ? nil : {
                if planDay.isAdjusted {
                    adjustedDayToEdit = planDay
                } else {
                    editing = EditTarget(dayID: planDay.day.id, dayNumber: planDay.day.dayNumber)
                }
            },
            onDuplicate: state.freeDays.isEmpty || planDay.day.exercises.isEmpty
                ? nil : { dayToDuplicate = planDay },
            onDelete: planDay.canBeDeleted ? { dayToDelete = planDay } : nil
        )
        return actions.isEmpty ? nil : actions
    }

    private var loggedWorkouts: Int {
        state.days.count(where: \.day.countsAsCompleted)
    }

    // A List rather than a ScrollView: reorder by long press, edge scrolling and
    // VoiceOver move actions all come free.
    private var plan: some View {
        List {
            Group {
                heading
                // An explicit rule, not a Divider: a list row lays out
                // horizontally, so a Divider draws as a vertical hairline.
                Rectangle()
                    .fill(Color.outlineDivider)
                    .frame(height: 1)
                weekRange
                if isHome {
                    todayCard
                    trackProgressLink
                }
            }
            .listRowSeparator(.hidden)
            .listRowInsets(.init(top: 0, leading: 0, bottom: Spacing.medium, trailing: 0))
            .listRowBackground(Color.clear)
            .moveDisabled(true)

            ForEach(state.days) { planDay in
                WorkoutDayCard(
                    weekday: WorkoutDateFormatter.weekday(planDay.date),
                    day: planDay.day,
                    isMissed: planDay.isMissed,
                    isPartlyDone: planDay.isPartlyDone,
                    finishedEarly: planDay.finishKind == .partial,
                    isAdjusted: planDay.isAdjusted,
                    derived: planDay.derived,
                    menu: menu(for: planDay),
                    onTap: { onDayTap(planDay.day) }
                )
                .listRowSeparator(.hidden)
                .listRowInsets(.init(top: 0, leading: 0, bottom: Spacing.medium, trailing: 0))
                .listRowBackground(Color.clear)
                .moveDisabled(isBrowsedWeek || planDay.isFrozen)
            }
            .onMove(perform: move)

            if state.days.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.extraSmall) {
                    Text(L10n.planEmptyWeekTitle)
                        .font(.sectionTitle)
                        .foregroundStyle(Color.onSurface)
                    Text(L10n.planEmptyWeekMessage)
                        .font(.body16)
                        .foregroundStyle(Color.onSurfaceMuted)
                }
                .listRowSeparator(.hidden)
                .listRowInsets(.init(top: 0, leading: 0, bottom: Spacing.medium, trailing: 0))
                .listRowBackground(Color.clear)
                .moveDisabled(true)
            }

            if canShapePlan && !state.freeDays.isEmpty {
                PrimaryButton(title: L10n.planAddWorkout, isPrimary: false) {
                    isAddingWorkout = true
                }
                .listRowSeparator(.hidden)
                .listRowInsets(.init(top: 0, leading: 0, bottom: Spacing.medium, trailing: 0))
                .listRowBackground(Color.clear)
                .moveDisabled(true)
            }

            if isHome && state.hasMemory {
                TextAction(title: L10n.trainingPreferences, action: onTrainingPreferences)
                    .listRowSeparator(.hidden)
                    .listRowInsets(.init(top: 0, leading: 0, bottom: Spacing.medium, trailing: 0))
                    .listRowBackground(Color.clear)
                    .moveDisabled(true)
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
        .contentMargins(.vertical, Spacing.medium, for: .scrollContent)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomAction }
    }

    // One card at most, and the adjustment wins: a change already applied is
    // what today is, and the remembered limit is only an offer.
    @ViewBuilder
    private var todayCard: some View {
        if let today = state.days.first(where: \.isToday) {
            if let adjustment = state.todayAdjustment {
                AdjustedTodayCard(kind: adjustment) { onDayTap(today.day) }
            } else if let preference = state.todayPreference {
                WeekdayPreferenceCard(
                    weekdayName: WorkoutDateFormatter.weekdayName(iso: preference.weekday),
                    minutes: preference.minutes
                ) {
                    onAdjustToday(today.day, preference.minutes)
                }
            }
        }
    }

    private var heading: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.yourWeeklyWorkoutPlan)
                .font(.screenTitle)
                .foregroundStyle(Color.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)

            // The last term keeps the menu on the current week opened from
            // Weekly Progress: it is the week that can be written again, and
            // without it that is the one week with nothing behind the button.
            if state.hasPlan && (isHome || state.canAddWeek || !isBrowsedWeek) {
                planMenu
            }
        }
    }

    private var planMenu: some View {
        Menu {
            if isHome && state.canStartNextWeek {
                Button(L10n.generateNextWeek, action: onStartNextWeek)
            }
            // The copy joins the plan at the end, so it waits for the same
            // moment as a generated week.
            if state.canAddWeek {
                Button(L10n.repeatThisWeek) {
                    onRepeatWeek()
                    // The copy lands with this screen still on top, so nothing
                    // else will re-read the plan for it.
                    model.refresh()
                }
            }
            // The other half of the same question: still in this week, so it
            // can be written again.
            if !state.canAddWeek {
                Button(L10n.regenerateWeek) {
                    askBeforeRewritingWeek {
                        if loggedWorkouts > 0 {
                            showRegenerateDialog = true
                        } else {
                            onRegenerateWeek()
                        }
                    }
                }
            }
            // Offered while the week is still being trained and there is
            // something untrained to clear; a week that is over offers the
            // next one instead.
            if canShapePlan && !state.canAddWeek && !state.untrainedDays.isEmpty {
                Button(L10n.planBuildOwn) { showBuildMyOwn = true }
            }
            // The same words once the week is over, when they mean the next
            // one: an empty week to fill, with nothing to clear and so nothing
            // to confirm.
            if isHome && state.canAddWeek {
                Button(L10n.planBuildOwn) {
                    onStartOwnWeek()
                    model.refresh()
                }
            }
            if isHome {
                Button(L10n.regeneratePlan) { askBeforeNewPlan { showLeaveDialog = true } }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.oneOff(18, .semibold))
                .foregroundStyle(Color.onSurface)
                .frame(width: 44, height: 44, alignment: .trailing)
        }
        .accessibilityLabel(L10n.planOptions)
    }

    private var weekRange: some View {
        Label {
            Text(L10n.weekRangeFormat(
                state.plan.weekNumber,
                WorkoutDateFormatter.weekRange(from: state.weekStart, to: state.weekEnd)
            ))
            .font(.body16)
            .foregroundStyle(Color.onSurface)
        } icon: {
            Image(systemName: "calendar")
                .foregroundStyle(Color.onSurface)
        }
        .font(.body14)
    }

    private var trackProgressLink: some View {
        Button(action: onTrackProgress) {
            Label {
                Text(L10n.trackWeeklyProgress + " →")
                    .font(.labelLarge)
            } icon: {
                Image(.moving)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
            }
            .foregroundStyle(Color.brandStrong)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // Training is offered wherever the live week was opened from; building the
    // next one is home's business.
    private var bottomAction: some View {
        VStack(spacing: 0) {
            // A session already under way comes before the next one to start:
            // the way back into it stands where the start button would, for as
            // long as it is still a session.
            if let live = state.liveSession, !isBrowsedWeek, let clock = live.sessionClock {
                TimelineView(.periodic(from: clock.startedAt, by: 1)) { moment in
                    if let seconds = clock.seconds(at: moment.date) {
                        SessionBar(title: live.day.title, seconds: seconds) { onStartWorkout(live.day) }
                    } else {
                        nextAction
                    }
                }
            } else {
                nextAction
            }
            // The one ad in the app, under the action rather than beside anything
            // that scrolls, and gone the moment Pro is active.
            if Self.showsAd(
                canShowAds: ads.canShowAds,
                hasRead: entitlements.hasRead,
                isPro: entitlements.isPro
            ) {
                AdBanner(adUnitID: Ads.planBannerUnitID)
                    .padding(.bottom, Spacing.small)
                    .background(Color.surfaceRaised)
            }
        }
    }

    @ViewBuilder
    private var nextAction: some View {
        if let next = state.nextWorkout, !isBrowsedWeek {
            pinned {
                PrimaryButton(
                    title: state.nextWorkoutIsToday ? L10n.startTodaysWorkout : L10n.startNextWorkout,
                    action: { onStartWorkout(next.day) }
                )
            }
        } else if isHome && state.canStartNextWeek {
            pinned { PrimaryButton(title: L10n.generateNextWeek, action: onStartNextWeek) }
        }
    }

    private func pinned(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.medium)
            .pinnedBar()
    }

    private var profileMenu: some View {
        @Bindable var preference = appearance
        return Menu {
            Button(L10n.updateProfile, action: onUpdateProfile)
            Button(L10n.proName, action: onOpenPro)
            Button(L10n.trainingPreferences, action: onTrainingPreferences)
            Picker(L10n.appearance, selection: $preference.mode) {
                ForEach(AppearanceMode.allCases, id: \.self) { mode in
                    Label(mode.label, systemImage: mode.symbol).tag(mode)
                }
            }
            .pickerStyle(.menu)
            // Only where consent law gives people something to change: Google
            // reports whether this region does, and the item follows it.
            if ads.privacyOptionsRequired {
                Button(L10n.adsPrivacyOptions) { Task { await ads.presentPrivacyOptions() } }
            }
            Button(L10n.aboutTheApp) { showAbout = true }
        } label: {
            Image(systemName: "person.crop.circle")
                .font(.oneOff(22))
                .foregroundStyle(Color.onSurface)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(L10n.profileAndApp)
    }

    private var noPlanYet: some View {
        NoPlanYet(onCreatePlan: onCreatePlan) {
            onStartOwnWeek()
            model.refresh()
        }
    }

    // The list hands back an insertion point, one past the source when a card
    // travels down; the plan speaks in destination indices.
    private func move(from source: IndexSet, to destination: Int) {
        guard let from = source.first else { return }
        model.moveDay(from: from, to: destination > from ? destination - 1 : destination)
    }
}

// A sheet rather than an alert: the documents have to be reachable without
// the paywall, and an alert cannot carry a link.
private struct AboutView: View {
    let versionName: String
    let buildNumber: Int

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    Text(L10n.appVersionFormat(versionName, buildNumber))
                    Text(L10n.appAboutMessage)
                    Text(L10n.healthDisclaimer)
                    Link(L10n.proTerms, destination: ProLinks.terms)
                        .foregroundStyle(Color.brandStrong)
                    Link(L10n.proPrivacy, destination: ProLinks.privacy)
                        .foregroundStyle(Color.brandStrong)
                }
                .font(.body16)
                .foregroundStyle(Color.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.large)
            }
            .background(Color.surfacePage)
            .navigationTitle(L10n.aboutTheApp)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.close) { dismiss() }
                }
            }
        }
    }
}

private struct AdjustedTodayCard: View {
    let kind: TodayAdjustmentKind
    var onViewWorkout: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.extraSmall) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.readyForToday)
                    .font(.sectionTitle)
                    .foregroundStyle(Color.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                StatusChip(label: L10n.adjusted, fill: .statusActive)
                    .layoutPriority(1)
            }
            Text(
                kind == .alternative
                    ? L10n.adjustedEquipmentCardBody
                    : L10n.adjustedTimeCardBody
            )
            .font(.body14)
            .foregroundStyle(Color.onSurfaceMuted)
            TextAction(title: L10n.viewTodaysWorkout, action: onViewWorkout)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.card)
        .overlay {
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .strokeBorder(Color.outlineControl, lineWidth: 1)
        }
    }
}

private struct WeekdayPreferenceCard: View {
    let weekdayName: String
    let minutes: Int
    var onReviewShorter: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.extraSmall) {
            Text(L10n.weekdayPreferenceFormat(weekdayName))
                .font(.sectionTitle)
                .foregroundStyle(Color.onSurface)
            Text(L10n.usuallyHaveMinutesFormat(minutes))
                .font(.body14)
                .foregroundStyle(Color.onSurfaceMuted)
            TextAction(title: L10n.reviewShorterVersion, action: onReviewShorter)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.card)
        .overlay {
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .strokeBorder(Color.outlineControl, lineWidth: 1)
        }
    }
}

#Preview {
    NavigationStack {
        WeeklyPlanView(dependencies: .preview, versionName: "1.0.0")
    }
    .environment(AppearancePreference())
}
