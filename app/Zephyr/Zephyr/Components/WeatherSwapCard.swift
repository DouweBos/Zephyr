// Components/WeatherSwapCard.swift
// Zephyr
//
// An outdoor session the forecast rules out, with one-tap alternatives that keep the week's load.

import SwiftUI
import ZephyrKit

struct WeatherSwapCard: View {
    let session: PlannedSession
    let verdict: WeatherVerdict
    let options: [SwapOption]
    let onApply: (SwapOption) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: verdict.issues.first?.symbol ?? "cloud.rain")
                    .font(.title3)
                    .foregroundStyle(Theme.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Format.relativeDay(session.date)): \(session.title)")
                        .font(.rowTitle)
                        .foregroundStyle(Theme.textPrimary)
                    Text(verdict.issues.map(\.title).joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            VStack(spacing: Theme.Spacing.sm) {
                ForEach(options) { option in
                    Button {
                        Haptics.play(.tap)
                        onApply(option)
                    } label: {
                        HStack {
                            Image(systemName: symbol(option)).frame(width: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.kind.title).font(.rowTitle)
                                Text(detail(option)).font(.caption).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                        }
                        .padding(Theme.Spacing.md)
                        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(option.kind.title). \(detail(option))")
                }
            }
        }
        .card()
    }

    private func symbol(_ option: SwapOption) -> String {
        switch option {
        case .indoor: "bicycle"
        case .strength: "figure.strengthtraining.traditional"
        case .move: "calendar.badge.clock"
        }
    }

    private func detail(_ option: SwapOption) -> String {
        switch option {
        case .indoor:
            "Same workout on the trainer, endurance trimmed by a quarter"
        case .strength(let id, let tss):
            "\(StrengthLibrary.session(id: id)?.name ?? "Strength"), about \(Format.tss(tss))"
        case .move(let date, let verdict):
            "\(Format.relativeDay(date)) looks drier" + (verdict.maxTemp.map { ", up to \(Int($0.rounded()))°" } ?? "")
        }
    }
}

#Preview("Weather swap card") {
    let app = AppSession.preview()
    let week = app.training.currentWeek!
    let session = week.sessions.first { $0.isOutdoorRide } ?? week.sessions[0]
    let verdict = WeatherVerdict(issues: [.rain(chance: 0.8), .wind(kph: 38)], hours: [])
    let options = SwapAdvisor.options(for: session, in: week, profile: app.training.profile, forecast: Fixtures.forecast(), today: .now)
    WeatherSwapCard(session: session, verdict: verdict, options: options.isEmpty ? [.indoor] : options) { _ in }
        .padding()
        .background(Theme.background)
}
