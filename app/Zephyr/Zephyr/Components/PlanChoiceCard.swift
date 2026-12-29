// Components/PlanChoiceCard.swift
// Zephyr
//
// Signing in with a plan on this device while the account already holds another: the rider keeps one of them.

import SwiftUI
import ZephyrKit

struct PlanChoiceCard: View {
    let choice: PlanChoice
    let keepThisDevice: () -> Void
    let useAccount: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(.title)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Keep which plan?").font(.cardTitle).foregroundStyle(Theme.textPrimary)
                    Text("Your account already has a plan, and so does this \(Self.device). Zephyr keeps one, with its "
                         + "settings; the other is replaced. Your rides stay either way.")
                        .font(.callout)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            row("On this \(Self.device)", plan: choice.local, symbol: Self.deviceSymbol)
            row("In your account", plan: choice.remote, symbol: "person.crop.circle")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.md) { buttons }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) { buttons }
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: 460, alignment: .leading)
    }

    private func row(_ title: String, plan: TrainingPlan, symbol: String) -> some View {
        let summary = PlanChoice.summary(plan)
        let from = summary.from.map { " from \(Format.dayMonth($0))" } ?? ""
        return Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Text("\(summary.weeks) \(summary.weeks == 1 ? "week" : "weeks")\(from) · \(summary.sessions) sessions")
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.accent)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var buttons: some View {
        Button(action: useAccount) { Text("Use my account's plan") }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        Button(action: keepThisDevice) { Text("Keep this \(Self.device)'s plan") }
            .buttonStyle(.bordered)
    }

    #if os(macOS)
    private static let device = "Mac"
    private static let deviceSymbol = "desktopcomputer"
    #else
    private static let device = "iPhone"
    private static let deviceSymbol = "iphone"
    #endif
}

/// Identifies the question for `.sheet(item:)`.
struct PlanChoiceItem: Identifiable {
    let choice: PlanChoice
    var id: String { "\(choice.local.id)-\(choice.remote.updatedAt.timeIntervalSince1970)" }
}

#Preview("Plan choice") {
    let plan = AppSession.preview().training.plan
    var other = plan
    other.weeks = Array(plan.weeks.prefix(2))
    return PlanChoiceCard(choice: PlanChoice(local: plan, remote: other), keepThisDevice: {}, useAccount: {})
        .background(Theme.background)
}
