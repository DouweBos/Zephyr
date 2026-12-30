// Views/OnboardingView.swift
// Zephyr
//
// After the first sign-in: the install's privacy choice (once), focus, time, equipment, where you ride, the rider and
// Strava (with Health on iPhone), then the plan is built.
// No event, no goal date.

import SwiftUI
import ZephyrKit

struct OnboardingView: View {
    @Environment(AppSession.self) private var app
    @State private var step = Step.welcome
    @State private var profile: AthleteProfile
    @State private var area: TrainingArea?
    /// Asked once per install, so a second rider on the Mac skips it.
    private let asksConsent: Bool

    enum Step: Int, CaseIterable {
        case welcome, privacy, focus, time, equipment, area, rider, connect, coach

        /// The Mac ends on the optional Claude step; the iPhone has no assistant.
        static var order: [Step] {
            #if os(macOS)
            allCases
            #else
            allCases.filter { $0 != .coach }
            #endif
        }
    }

    /// `seed` carries a chosen sample plan's focus and hours.
    init(seed: AthleteProfile = AthleteProfile(), start: Step = .welcome, asksConsent: Bool = false) {
        _profile = State(initialValue: seed)
        _step = State(initialValue: start)
        self.asksConsent = asksConsent || start == .privacy
    }

    private var steps: [Step] { Step.order.filter { $0 != .privacy || asksConsent } }

    var body: some View {
        VStack(spacing: 0) {
            ProgressView(value: Double(position), total: Double(steps.count - 1))
                .tint(Theme.accent)
                .padding(Theme.Spacing.lg)
                .accessibilityLabel("Step \(position + 1) of \(steps.count)")
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    content
                }
                .padding(Theme.Spacing.xl)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .id(step)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
            footer
        }
        .background(Theme.background)
        .animation(.snappy, value: step)
        .interactiveDismissDisabled()
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            Image(systemName: "wind").font(.system(size: 56)).foregroundStyle(Theme.accent).padding(.top, Theme.Spacing.xl)
            Text("Train like a pro, all year").font(.largeTitle.weight(.semibold))
            Text("Zephyr builds rolling base, build and recovery blocks around your week, adds strength, "
                 + "swaps sessions when the weather turns, and adapts every week to what you actually rode. No race date needed.")
                .foregroundStyle(Theme.textSecondary)
        case .focus:
            title("What do you want to get better at?", "This shapes which hard sessions you get. Change it any time.")
            FocusPicker(focus: $profile.focus)
            if profile.focus == .comeback {
                ComebackBreakPicker(profile: $profile).pickerStyle(.segmented).card()
            }
        case .time:
            title("How much time do you have?", "Set the minutes you can ride each day. Zephyr won't plan past them.")
            Stepper("About \(profile.weeklyHours.formatted(.number.precision(.fractionLength(0...1)))) hours a week",
                    value: $profile.weeklyHours, in: 3...20, step: 0.5)
                .card()
            VStack(spacing: Theme.Spacing.sm) { AvailabilityEditor(profile: $profile) }.card()
        case .equipment:
            title("What do you train with?", "Indoor sessions use a smart trainer in ERG; strength sessions match your equipment.")
            Toggle("I have a smart trainer", isOn: $profile.hasSmartTrainer).card()
            Picker("Strength equipment", selection: $profile.equipment) {
                ForEach(Equipment.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            .card()
            Stepper("Strength sessions: \(profile.strengthPerWeek) per week", value: $profile.strengthPerWeek, in: 0...2).card()
        case .area:
            OnboardingAreaStep(area: $area)
        case .rider:
            title("A bit about you", "Weight gives W/kg. Leave FTP to Zephyr: it's estimated from your rides once they're imported.")
            Form { RiderFields(profile: $profile, estimatedFTP: app.training.ftp) }
                .formStyle(.grouped)
                .frame(minHeight: 320)
                .scrollDisabled(true)
        case .privacy:
            OnboardingPrivacyStep()
        case .connect:
            OnboardingConnectStep()
        case .coach:
            #if os(macOS)
            ClaudeOnboardingStep()
            #endif
        }
    }

    private var position: Int { steps.firstIndex(of: step) ?? 0 }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(text).font(.pageTitle)
            Text(detail).foregroundStyle(Theme.textSecondary)
        }
    }

    private var footer: some View {
        HStack {
            if step != .welcome {
                Button("Back") { move(-1) }.buttonStyle(.bordered)
            }
            Spacer()
            if step == .privacy {
                Button("Just count me") { choosePrivacy(shares: false) }.buttonStyle(.bordered)
                Button("Share anonymous data") { choosePrivacy(shares: true) }.buttonStyle(.borderedProminent)
            } else if step == steps.last {
                Button("Build my plan") {
                    Haptics.play(.success)
                    Task { await app.completeOnboarding(profile, area: area) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(app.catalog.phase != .ready)
            } else {
                Button(step == .welcome ? "Get started" : "Continue") { move(1) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .padding(Theme.Spacing.lg)
        .background(.bar)
    }

    private func move(_ delta: Int) {
        Haptics.play(.tap)
        let next = position + delta
        if steps.indices.contains(next) { step = steps[next] }
    }

    private func choosePrivacy(shares: Bool) {
        app.setSharesUsageData(shares)
        move(1)
    }
}

#Preview("Onboarding") {
    OnboardingView().environment(AppSession.preview(onboarded: false))
}

#Preview("Onboarding, privacy choice") {
    OnboardingView(start: .privacy).environment(AppSession.preview(onboarded: false))
}

#Preview("Onboarding, where you ride step") {
    OnboardingView(start: .area).environment(AppSession.preview(onboarded: false))
}

#Preview("Onboarding, connect step") {
    OnboardingView(start: .connect).environment(AppSession.preview(onboarded: false))
}
