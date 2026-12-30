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
    var limiterEnded = false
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
                TrainMyLimiterToggle(limiter: profile.limiter, isOn: trainsLimiter, ended: limiterEnded,
                                     onChange: onTrainLimiter)
            }
            Text(Self.caption(profile.sex))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    static func caption(_ sex: Sex) -> String {
        "Your best 5 s, 1 min, 5 min and 20 min (or a newer FTP you set) of the last 90 days in W/kg, "
            + "scored from untrained (0) to world class (100) on Coggan's \(sex == .female ? "women's" : "men's") power profile."
    }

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
        if score.isHandSet { return "\(watts) · set by you" }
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
    /// A profile from W/kg at 5 s, 1 min, 5 min and 20 min with the backend's scores for them, for previews and snapshots.
    static func preview(_ perKg: [Double], scores raw: [Double], kg: Double = 70, type: RiderType?,
                        confidence: ProfileConfidence?, strengths: [PowerDimension] = [], limiter: PowerDimension?,
                        missing: [PowerDimension] = [], sex: Sex = .male) -> RiderProfile {
        let date = Date.now.addingTimeInterval(-86_400 * 5)
        // Threshold is 93% of the 20-minute best.
        let ftp = perKg[3] * kg * 0.93
        let scores = PowerDimension.allCases.enumerated().map { index, dimension in
            let watts = dimension == .ftp ? ftp : perKg[index] * kg
            return DimensionScore(dimension: dimension, watts: watts, wattsPerKg: watts / kg, ratioToFTP: watts / ftp,
                                  rawScore: raw[index], date: date)
        }
        return RiderProfile(scores: scores, missing: missing, type: type, confidence: confidence, strengths: strengths,
                            limiter: limiter, sex: sex)
    }

    static let previewSprinter = preview([22.1, 8.9, 4.7, 4.1], scores: [77.9, 51.9, 40.3, 36.4], type: .sprinter,
                                         confidence: .high, strengths: [.neuromuscular], limiter: .ftp)
    static let previewPuncheur = preview([15.7, 9.7, 5.7, 4.3], scores: [31.9, 66.7, 60.9, 40.6], type: .puncheur,
                                         confidence: .high, strengths: [.anaerobic, .map], limiter: .neuromuscular)
    static let previewClimber = preview([15.5, 8.6, 5.7, 5.1], scores: [30.5, 46.3, 60.9, 57.6], kg: 58, type: .climber,
                                        confidence: .high, strengths: [.map, .ftp], limiter: .neuromuscular)
    static let previewTimeTrialist = preview([13.4, 7.3, 5.0, 4.6], scores: [15.4, 22.2, 46.5, 47.0], kg: 82,
                                             type: .timeTrialist, confidence: .high, strengths: [.ftp, .map],
                                             limiter: .neuromuscular)
    static let previewAllrounder = preview([18.2, 8.8, 5.2, 4.7], scores: [49.9, 50.0, 50.6, 49.1], type: .allrounder,
                                           confidence: .high, limiter: nil)
    static let previewIncomplete = preview([8.0, 8.6, 5.0, 4.4], scores: [-23.4, 46.3, 46.5, 42.7], type: nil,
                                           confidence: nil, limiter: nil, missing: [.neuromuscular])
    static let previewWoman = preview([13.9, 7.0, 4.6, 3.9], scores: [45.5, 46.2, 52.2, 46.6], kg: 58, type: .allrounder,
                                      confidence: .moderate, limiter: .neuromuscular, sex: .female)
}

#Preview("Rider profile") {
    ScrollView {
        VStack(spacing: Theme.Spacing.lg) {
            RiderProfileCard(profile: .previewSprinter, onTrainLimiter: { _ in })
            RiderProfileCard(profile: .previewClimber, trainsLimiter: true, onTrainLimiter: { _ in })
            RiderProfileCard(profile: .previewWoman, limiterEnded: true, onTrainLimiter: { _ in })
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
