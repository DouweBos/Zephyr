// Components/StrengthFields.swift
// Zephyr
//
// Strength training as a clear choice, shared by Settings and onboarding: on or off, then how many a week and where.

import SwiftUI
import ZephyrKit

struct StrengthFields: View {
    @Binding var profile: AthleteProfile
    /// The count turning strength back on restores, for as long as the view lives.
    @State private var lastCount = AthleteProfile.maxStrengthPerWeek

    var body: some View {
        Toggle("Strength training", isOn: Binding(
            get: { profile.plansStrength },
            set: { on in
                if !on { lastCount = max(profile.strengthPerWeek, 1) }
                profile.setStrength(on, count: lastCount)
            }
        ))
        if profile.plansStrength {
            LabeledContent("Sessions a week") {
                Picker("Sessions a week", selection: $profile.strengthPerWeek) {
                    ForEach(1...AthleteProfile.maxStrengthPerWeek, id: \.self) { Text("\($0)").tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            Picker("Where", selection: $profile.equipment) {
                ForEach(Equipment.allCases) { Text($0.title).tag($0) }
            }
        }
    }

    /// What the choice means, under the fields.
    static func explanation(for profile: AthleteProfile) -> String {
        guard profile.plansStrength else {
            return "Off: Zephyr plans and offers rides only. The library still has every strength session to do by hand."
        }
        return "On easy days, with sets, reps and rest for where you train: up to two a week in base, one in build and "
            + "recovery, since one a week keeps the strength while the riding is hardest. "
            + "\(profile.equipment.title): \(profile.equipment.detail)"
    }
}

/// The strength fields as a Form section, for Settings.
struct StrengthSection: View {
    @Binding var profile: AthleteProfile

    var body: some View {
        Section {
            StrengthFields(profile: $profile)
        } header: {
            Text("Strength")
        } footer: {
            Text(StrengthFields.explanation(for: profile))
        }
    }
}

#Preview("Strength on") {
    @Previewable @State var profile = Fixtures.athlete
    Form { StrengthSection(profile: $profile) }.formStyle(.grouped)
}

#Preview("Strength off") {
    @Previewable @State var profile: AthleteProfile = {
        var profile = Fixtures.athlete
        profile.setStrength(false)
        return profile
    }()
    Form { StrengthSection(profile: $profile) }.formStyle(.grouped)
}

#Preview("Onboarding card", traits: .sizeThatFitsLayout) {
    @Previewable @State var profile = Fixtures.athlete
    VStack(alignment: .leading, spacing: Theme.Spacing.sm) { StrengthFields(profile: $profile) }
        .card()
        .padding()
        .background(Theme.background)
}
