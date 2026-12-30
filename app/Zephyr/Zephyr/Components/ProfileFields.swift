// Components/ProfileFields.swift
// Zephyr
//
// The rider's settings as form sections, shared by Settings and onboarding.

import SwiftUI
import ZephyrKit

struct FocusPicker: View {
    @Binding var focus: TrainingFocus

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ForEach(TrainingFocus.allCases) { option in
                Button { focus = option } label: {
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: option.symbol).frame(width: 28).foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                            Text(option.summary).font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: focus == option ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(focus == option ? Theme.accent : Theme.textSecondary)
                    }
                    .padding(Theme.Spacing.md)
                    .background(focus == option ? Theme.selectionFill : Theme.subtleFill,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(focus == option ? .isSelected : [])
            }
        }
    }
}

struct AvailabilityEditor: View {
    @Binding var profile: AthleteProfile

    /// Each day and the switch are rows of their own, so a Form gives each its full row height; a card wraps it in a stack.
    var body: some View {
        Group {
            ForEach(Weekday.allCases) { day in
                HStack(spacing: Theme.Spacing.sm) {
                    Stepper(value: Binding(
                        get: { profile.minutes(on: day) },
                        set: { profile.availability[day] = $0 }
                    ), in: 0...360, step: 15) {
                        HStack {
                            Text(day.title)
                            Spacer()
                            Text(profile.minutes(on: day) == 0 ? "Rest" : Format.minutes(profile.minutes(on: day)))
                                .font(.monoCaption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .accessibilityLabel("\(day.title) available time")
                    .accessibilityValue(profile.minutes(on: day) == 0 ? "Rest" : Format.minutes(profile.minutes(on: day)))
                    if profile.trainingTimes != nil, profile.minutes(on: day) > 0 {
                        DatePicker("\(day.title) training time", selection: time(on: day), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .accessibilityLabel("\(day.title) training time")
                    }
                }
            }
            Toggle("Training times", isOn: Binding(
                get: { profile.trainingTimes != nil },
                set: { profile.trainingTimes = $0 ? Self.defaultTimes : nil }
            ))
        }
    }

    /// Evenings on weekdays, mornings at the weekend, until the rider sets their own.
    static let defaultTimes: [Weekday: Int] = Dictionary(uniqueKeysWithValues: Weekday.allCases.map {
        ($0, $0 >= .saturday ? 9 * 60 : 18 * 60)
    })

    private func time(on day: Weekday) -> Binding<Date> {
        let midnight = Calendar.current.startOfDay(for: .now)
        return Binding(
            get: { midnight.addingTimeInterval(Double(profile.trainingTime(on: day) ?? Self.defaultTimes[day] ?? 18 * 60) * 60) },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                profile.trainingTimes?[day] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

/// Get back into it: how long the break was, which sets how low the comeback starts.
struct ComebackBreakPicker: View {
    @Binding var profile: AthleteProfile

    var body: some View {
        Picker("Time off the bike", selection: Binding(
            get: { profile.comebackBreak ?? .oneToThreeMonths },
            set: { profile.comebackBreak = $0 }
        )) {
            ForEach(ComebackBreak.allCases) { Text($0.title).tag($0) }
        }
    }
}

struct TrainingFields: View {
    @Binding var profile: AthleteProfile

    var body: some View {
        Section("Training") {
            Picker("Focus", selection: $profile.focus) {
                ForEach(TrainingFocus.allCases) { Text($0.title).tag($0) }
            }
            if profile.focus == .comeback { ComebackBreakPicker(profile: $profile) }
            LabeledContent("Hours per week") {
                Stepper("\(profile.weeklyHours.formatted(.number.precision(.fractionLength(0...1)))) h",
                        value: $profile.weeklyHours, in: 3...20, step: 0.5)
            }
            Stepper("Strength sessions: \(profile.strengthPerWeek) per week", value: $profile.strengthPerWeek, in: 0...2)
            Picker("Strength equipment", selection: $profile.equipment) {
                ForEach(Equipment.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Smart trainer for indoor rides", isOn: $profile.hasSmartTrainer)
        }
        Section {
            AvailabilityEditor(profile: $profile)
        } header: {
            Text("Available time")
        } footer: {
            Text("Zephyr fits sessions into these windows and keeps long rides for the days with the most time. "
                 + "With training times, Plan in your calendar books each session as a timed block with an alert.")
        }
    }
}

struct RiderFields: View {
    @Binding var profile: AthleteProfile
    let estimatedFTP: Double
    /// Why the estimate may read low, when its hard efforts are getting old.
    var estimateNote: String?
    /// The fatigue constant fitted from the rider's year, which stands in for the 7-day default.
    var fittedFatigueDays: Double?

    var body: some View {
        Section {
            LabeledContent("Weight") {
                Stepper("\(Int(profile.weightKg)) kg", value: $profile.weightKg, in: 35...150, step: 1)
            }
            Picker("Sex", selection: $profile.sex) {
                Text("Not set").tag(Sex?.none)
                ForEach(Sex.allCases) { Text($0.title).tag(Sex?.some($0)) }
            }
            Toggle("Set FTP by hand", isOn: Binding(
                get: { profile.ftpOverride != nil },
                set: { profile.ftpOverride = $0 ? (profile.ftpOverride ?? estimatedFTP.rounded()) : nil }
            ))
            if let ftp = profile.ftpOverride {
                LabeledContent("FTP") {
                    Stepper("\(Int(ftp)) W", value: Binding(get: { ftp }, set: { profile.ftpOverride = $0 }), in: 80...500, step: 5)
                }
            }
            Toggle("Plan fitness tests", isOn: Binding(
                get: { profile.includesTests },
                set: { profile.plansTests = $0 }
            ))
            LabeledContent("Max heart rate") {
                Stepper("\(profile.maxHeartRate) bpm", value: $profile.maxHeartRate, in: 120...230)
            }
            LabeledContent("Resting heart rate") {
                Stepper("\(profile.restingHeartRate) bpm", value: $profile.restingHeartRate, in: 30...100)
            }
            Toggle("Set threshold heart rate", isOn: Binding(
                get: { profile.thresholdHeartRateOverride != nil },
                set: { profile.thresholdHeartRateOverride = $0 ? Int(profile.thresholdHeartRate.rounded()) : nil }
            ))
            if let threshold = profile.thresholdHeartRateOverride {
                LabeledContent("Threshold heart rate") {
                    Stepper("\(threshold) bpm", value: Binding(get: { threshold }, set: { profile.thresholdHeartRateOverride = $0 }),
                            in: 100...210)
                }
            }
            LabeledContent("Fatigue fades over") {
                let standard = fittedFatigueDays ?? FitnessModel.fatigueDays
                let days = profile.fatigueDays == nil ? standard : profile.fatigueTimeConstant
                Stepper("\(Int(days)) days", value: Binding(
                    get: { days },
                    set: { profile.fatigueDays = $0 == standard ? nil : $0 }
                ), in: 4...12, step: 1)
            }
        } header: {
            Text("You")
        } footer: {
            Text((profile.ftpOverride == nil
                  ? "FTP is estimated from your rides: \(Int(estimatedFTP.rounded())) W."
                    + (estimateNote.map { " \($0)." } ?? "")
                  : "Your FTP overrides the estimate of \(Int(estimatedFTP.rounded())) W.")
                 + " Fitness tests come every other cycle; a test can set your FTP when it's done."
                 + " Sex is optional: it picks the women's or men's table your rider profile is scored on (men's when not set)."
                 + " Threshold heart rate scores rides without power; measured is better than the 90% of max guess."
                 + (fittedFatigueDays.map { " Fatigue fades over \(Int($0)) days for you, fitted from your last year of rides." }
                    ?? " Fatigue fades over 7 days for most riders; older or slower-recovering riders may want longer."))
        }
    }
}

struct WeatherFields: View {
    @Binding var thresholds: WeatherThresholds

    var body: some View {
        Section {
            LabeledContent("Rain chance above") {
                Stepper("\(Int(thresholds.maxRainChance * 100))%", value: $thresholds.maxRainChance, in: 0.1...1, step: 0.1)
            }
            LabeledContent("Wind above") {
                Stepper("\(Int(thresholds.maxWindKph)) km/h", value: $thresholds.maxWindKph, in: 15...70, step: 5)
            }
            LabeledContent("Colder than") {
                Stepper("\(Int(thresholds.minTempC))°", value: $thresholds.minTempC, in: -10...15)
            }
            LabeledContent("Hotter than") {
                Stepper("\(Int(thresholds.maxTempC))°", value: $thresholds.maxTempC, in: 22...42)
            }
        } header: {
            Text("Weather swaps")
        } footer: {
            Text("Outdoor rides with weather past these limits get a swap card: indoors, strength or a drier day.")
        }
    }
}

#Preview("Profile fields") {
    @Previewable @State var profile = Fixtures.athlete
    Form {
        TrainingFields(profile: $profile)
        RiderFields(profile: $profile, estimatedFTP: 262)
        WeatherFields(thresholds: $profile.weather)
    }
    .formStyle(.grouped)
}

#Preview("Training times") {
    @Previewable @State var profile: AthleteProfile = {
        var profile = Fixtures.athlete
        profile.trainingTimes = AvailabilityEditor.defaultTimes
        return profile
    }()
    Form { TrainingFields(profile: $profile) }.formStyle(.grouped)
}

#Preview("Focus picker") {
    @Previewable @State var focus = TrainingFocus.climbing
    FocusPicker(focus: $focus).padding().background(Theme.background)
}

#Preview("Comeback break") {
    @Previewable @State var profile: AthleteProfile = {
        var profile = Fixtures.athlete
        profile.focus = .comeback
        return profile
    }()
    Form { TrainingFields(profile: $profile) }.formStyle(.grouped)
}
