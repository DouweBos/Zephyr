// Components/RiderProfileCard.swift
// Zephyr
//
// The rider's power profile on Progress: four dimension scores, the rider type with its strengths and limiter, how far
// the data carries it, and "Train my limiter".

import SwiftUI
import ZephyrKit

struct RiderProfileCard: View {
    let profile: RiderProfile
    var trainsLimiter = false
    var onTrainLimiter: ((Bool) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            header
            VStack(spacing: Theme.Spacing.sm) {
                ForEach(PowerDimension.allCases) { dimension in
                    DimensionBar(dimension: dimension, score: profile.score(dimension),
                                 isMissing: profile.missing.contains(dimension), role: role(of: dimension))
                }
            }
            if profile.isComplete { strengthsRow } else { dataNote }
            if let onTrainLimiter {
                Divider()
                Toggle(isOn: Binding(get: { trainsLimiter }, set: onTrainLimiter)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Train my limiter").font(.rowTitle)
                        Text(limiterCaption).font(.caption).foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityHint(limiterCaption)
            }
            Text(Self.caption)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    static let caption = "Your best 5 s, 1 min, 5 min and 20 min of the last 90 days in W/kg, "
        + "scored from untrained (0) to world class (100) on Coggan's power profile."

    @ViewBuilder private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Rider profile").font(.cardTitle)
            Spacer()
            if let confidence = profile.confidence {
                Text(confidence.title).font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        if let type = profile.type {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                Image(systemName: type.symbol)
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(type.title).font(.metric)
                    Text(type.explanation).font(.subheadline).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var strengthsRow: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if !profile.strengths.isEmpty {
                Label("Strength: \(list(profile.strengths))", systemImage: "arrow.up.circle")
            }
            if let limiter = profile.limiter {
                Label("Limiter: \(NudgeFocus.phrase(limiter.title)) (\(limiter.durationLabel))", systemImage: "arrow.down.circle")
            } else {
                Label("No limiter stands out", systemImage: "equal.circle")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.textPrimary)
    }

    private var dataNote: some View {
        Label {
            Text("Not enough data yet. To complete your profile, ride \(efforts) in the next few weeks.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle")
        }
        .font(.subheadline)
        .foregroundStyle(Theme.textSecondary)
    }

    private var efforts: String { profile.missing.map(\.effortToComplete).formatted(.list(type: .and)) }

    private var limiterCaption: String {
        guard let limiter = profile.limiter else {
            return "Leans quality sessions towards your limiter once your profile shows one."
        }
        return "Leans quality sessions towards \(limiter.focus.phrase), within your plan's safety rules."
    }

    private func role(of dimension: PowerDimension) -> DimensionBar.Role {
        if profile.limiter == dimension { return .limiter }
        return profile.strengths.contains(dimension) ? .strength : .plain
    }

    private func list(_ dimensions: [PowerDimension]) -> String {
        dimensions.map { "\(NudgeFocus.phrase($0.title)) (\($0.durationLabel))" }.formatted(.list(type: .and))
    }
}

/// One dimension's score as a bar out of 100, with its watts, W/kg and multiple of FTP.
private struct DimensionBar: View {
    enum Role { case plain, strength, limiter }

    let dimension: PowerDimension
    let score: DimensionScore?
    let isMissing: Bool
    let role: Role

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(dimension.title).font(.rowTitle)
                Text(dimension.durationLabel).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(detail).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                Text(isMissing ? "–" : "\(score?.score ?? 0)").font(.metricSmall).frame(minWidth: 32, alignment: .trailing)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.subtleFill)
                    if isMissing {
                        Capsule().strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    } else if let score {
                        Capsule().fill(fill)
                            .frame(width: max(6, geometry.size.width * Double(score.score) / 100))
                    }
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(dimension.title), \(dimension.durationLabel)")
        .accessibilityValue(accessibilityValue)
    }

    private var fill: Color {
        switch role {
        case .plain: Theme.accent.opacity(0.55)
        case .strength: Theme.accent
        case .limiter: Theme.warning
        }
    }

    private var detail: String {
        guard let score else { return "No recent effort" }
        let watts = "\(Int(score.watts.rounded())) W · \(score.wattsPerKg.formatted(.number.precision(.fractionLength(1)))) W/kg"
        if isMissing { return "\(watts) · not all-out" }
        return dimension == .ftp ? watts : "\(watts) · \(score.ratioToFTP.formatted(.number.precision(.fractionLength(1))))× FTP"
    }

    private var accessibilityValue: String {
        guard let score, !isMissing else { return "Not enough data. Ride \(dimension.effortToComplete)." }
        let role = switch self.role {
        case .plain: ""
        case .strength: " A strength."
        case .limiter: " Your limiter."
        }
        return "\(score.score) out of 100. \(Int(score.watts.rounded())) watts, "
            + "\(score.wattsPerKg.formatted(.number.precision(.fractionLength(1)))) watts per kilogram.\(role)"
    }
}

extension RiderProfile {
    /// A profile from W/kg at 5 s, 1 min, 5 min and 20 min, for previews and snapshots.
    static func preview(_ perKg: [Double], kg: Double = 70, now: Date = .now) -> RiderProfile {
        let curve = Dictionary(uniqueKeysWithValues: zip([5, 60, 300, 1200], perKg.map { $0 * kg }))
        let ride = Activity(id: "preview", source: .zephyr, name: "Ride", sport: .ride,
                            startDate: now.addingTimeInterval(-86_400 * 5), durationSec: 3_600, meanMax: curve)
        return assess(activities: [ride], weightKg: kg, ftp: nil, now: now)
    }

    static let previewSprinter = preview([22.1, 8.9, 4.7, 4.1])
    static let previewPuncheur = preview([15.7, 9.7, 5.7, 4.3])
    static let previewClimber = preview([15.5, 8.6, 5.7, 5.1], kg: 58)
    static let previewTimeTrialist = preview([13.4, 7.3, 5.0, 4.6], kg: 82)
    static let previewAllrounder = preview([18.2, 8.8, 5.2, 4.7])
    static let previewIncomplete = preview([8.0, 8.6, 5.0, 4.4])
}

#Preview("Rider profile") {
    ScrollView {
        VStack(spacing: Theme.Spacing.lg) {
            RiderProfileCard(profile: .previewSprinter, onTrainLimiter: { _ in })
            RiderProfileCard(profile: .previewClimber, trainsLimiter: true, onTrainLimiter: { _ in })
        }
        .padding()
    }
    .background(Theme.background)
}

#Preview("Rider profile types") {
    ScrollView {
        VStack(spacing: Theme.Spacing.lg) {
            RiderProfileCard(profile: .previewPuncheur)
            RiderProfileCard(profile: .previewTimeTrialist)
            RiderProfileCard(profile: .previewAllrounder)
        }
        .padding()
    }
    .background(Theme.background)
}

#Preview("Rider profile, not enough data") {
    RiderProfileCard(profile: .previewIncomplete, onTrainLimiter: { _ in })
        .padding()
        .background(Theme.background)
}
