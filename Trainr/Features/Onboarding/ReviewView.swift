import SwiftUI

struct ReviewView: View {
    let profile: UserProfile
    var isRegenerating = false
    var isProfileUpdate = false
    let onConfirm: () -> Void
    // Offered only where a first week is about to be written: someone who
    // already knows what they train can start from an empty one instead.
    var onBuildOwn: (() -> Void)?
    let onBack: () -> Void
    let onEdit: (Route) -> Void

    var body: some View {
        ScreenScaffold(
            onBack: onBack,
            closeInsteadOfBack: isRegenerating || isProfileUpdate
        ) {
            VStack(spacing: Spacing.small) {
                PrimaryButton(
                    title: isProfileUpdate ? L10n.saveProfile : L10n.generateMyWorkoutPlan,
                    action: onConfirm
                )
                if let onBuildOwn {
                    QuietAction(title: L10n.reviewBuildOwn, action: onBuildOwn)
                }
                // With the button rather than at the end of the scroll: this is
                // the moment it matters. Under it rather than over it: the bar
                // is capped, and whatever comes second is the part that scrolls.
                if !isProfileUpdate {
                    Text(L10n.healthDisclaimer)
                        .font(.body12)
                        .foregroundStyle(Color.onSurfaceMuted)
                }
            }
        } content: {
            if !isRegenerating && !isProfileUpdate {
                StepProgressBar(currentStep: 6, totalSteps: 7)
                    .padding(.horizontal, Spacing.large)
            }

            ScreenContent {
                Spacer().frame(height: Spacing.extraLarge)
                ScreenTitle(text: L10n.yourFitnessProfile)
                Spacer().frame(height: Spacing.small)
                Subtitle(text: isProfileUpdate
                    ? L10n.reviewProfileDescription : L10n.reviewDescription)
                Spacer().frame(height: Spacing.extraLarge)

                ProfileSection(
                    title: L10n.personalInformation,
                    items: [
                        (L10n.nameLabel, profile.firstName),
                        (L10n.ageLabel, L10n.yearsOldFormat(profile.age)),
                        (L10n.genderLabel, profile.gender.displayName),
                        (L10n.experienceLabel, profile.experienceLevel.displayName)
                    ],
                    onEdit: { onEdit(.basicInfo(editing: true)) }
                )

                Spacer().frame(height: Spacing.screen)

                ProfileSection(
                    title: L10n.measurementsLabel,
                    items: [
                        (L10n.heightLabel, heightText),
                        (L10n.weightLabel, weightText)
                    ],
                    onEdit: { onEdit(.bodyMetrics(editing: true)) }
                )

                Spacer().frame(height: Spacing.screen)

                ProfileSection(
                    title: L10n.fitnessGoalsLabel,
                    items: [
                        (L10n.mainGoalLabel, profile.fitnessGoal.displayName)
                    ],
                    onEdit: { onEdit(.fitnessGoal(editing: true)) }
                )

                Spacer().frame(height: Spacing.screen)

                ProfileSection(
                    title: L10n.workoutSetupLabel,
                    items: setupItems,
                    onEdit: { onEdit(.workoutSetup(editing: true)) }
                )

                Spacer().frame(height: Spacing.screen)

                ProfileSection(
                    title: L10n.limitationsLabel,
                    items: [
                        (L10n.injuriesConcernsLabel, profile.injuries.isEmpty
                            ? L10n.noneLabel
                            : profile.injuries.map(\.displayName).joined(separator: ", "))
                    ],
                    onEdit: { onEdit(.limitations(editing: true)) }
                )

                Spacer().frame(height: Spacing.extraLarge)

                if !isProfileUpdate {
                    AIPreviewCard(profile: profile)
                    Spacer().frame(height: Spacing.medium)
                }
            }
        }
    }

    // Read back in the units they were entered in; the profile is stored in cm and kg either way.
    private var heightText: String {
        if profile.bodyUnitSystem == .imperial {
            BodyMetricsConverter.convertHeightToImperial(String(Int(profile.height)))
        } else {
            L10n.heightCmFormat(Int(profile.height))
        }
    }

    private var weightText: String {
        if profile.bodyUnitSystem == .imperial {
            L10n.weightLbsFormat(
                BodyMetricsConverter.convertWeightToImperial(String(profile.weight)))
        } else {
            L10n.weightKgFormat(profile.weight)
        }
    }

    private var setupItems: [(String, String)] {
        var items: [(String, String)] = [
            (L10n.equipmentLabelFull, equipmentText)
        ]
        if let liftingUnits = profile.liftingUnitSystem {
            items.append((
                L10n.weightsInLabel,
                liftingUnits == .imperial ? L10n.weightColumnLbs : L10n.weightColumn
            ))
        }
        items.append((L10n.scheduleLabel, profile.workoutDaysPerWeek == 0
            ? L10n.flexibleSchedule
            : L10n.daysPerWeekFormat(profile.workoutDaysPerWeek)))
        items.append((L10n.durationLabel, L10n.durationMinutesFormat(profile.workoutDuration)))
        return items
    }

    private var equipmentText: String {
        if profile.availableEquipment.isEmpty || profile.availableEquipment.contains(.none) {
            L10n.equipmentNone
        } else {
            profile.availableEquipment.map(\.displayName).joined(separator: ", ")
        }
    }
}

private struct ProfileSection: View {
    let title: String
    let items: [(String, String)]
    let onEdit: () -> Void

    var body: some View {
        VStack(spacing: Spacing.card) {
            HStack {
                SectionTitle(text: title)
                Spacer()
                Button(L10n.edit, action: onEdit)
                    .font(.labelLarge)
                    .foregroundStyle(Color.brandStrong)
                    .accessibilityLabel(L10n.editSection(title))
            }
            ForEach(items, id: \.0) { label, value in
                HStack(alignment: .top, spacing: Spacing.card) {
                    Text(label)
                        .font(.body16)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.onSurfaceMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(value)
                        .font(.body16)
                        .foregroundStyle(Color.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(Spacing.card)
        .background(Color.surfacePanel,
                    in: RoundedRectangle(cornerRadius: CornerRadius.medium))
    }
}

private struct AIPreviewCard: View {
    let profile: UserProfile

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: Spacing.small) {
                Image(.smartToy)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 24, height: 24)
                    .foregroundStyle(Color.onSurfaceEmphasis)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.extraSmall) {
                    Text(L10n.routinePreviewLabel)
                        .font(.fieldLabel)
                        .foregroundStyle(Color.onSurfaceEmphasis)
                    Text(L10n.routineDescription(
                        profile.workoutDaysPerWeek == 0
                            ? L10n.flexibleSchedule
                            : L10n.programLengthFormat(profile.workoutDaysPerWeek),
                        profile.fitnessGoal.focusPhrase
                    ))
                    .font(.body14)
                    .foregroundStyle(Color.onSurfaceEmphasis.opacity(0.9))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Spacing.medium)
            .background(Color.surfaceEmphasis)

            Rectangle().fill(Color.brand).frame(height: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.medium))
    }
}

#Preview {
    ReviewView(
        profile: UserProfile(firstName: "Alex", age: 30, height: 175, weight: 70),
        onConfirm: {}, onBack: {}, onEdit: { _ in }
    )
}
