// Components/SwapComparisonCard.swift
// Zephyr
//
// A planned session beside the workout swapped in for it: load, length and minutes per zone, the week's load before
// and after, and what the swap breaks in the week's plan.

import SwiftUI
import ZephyrKit

struct SwapComparisonCard: View {
    let preview: CustomSwapPreview

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .top, spacing: Theme.Spacing.lg) {
                side("PLANNED", preview.planned)
                Image(systemName: "arrow.right").foregroundStyle(Theme.textSecondary).padding(.top, Theme.Spacing.lg)
                    .accessibilityHidden(true)
                side("YOURS", preview.replacement)
            }
            Text(deltaText)
                .font(.monoCaption)
                .foregroundStyle(abs(preview.tssDelta) < 5 ? Theme.textSecondary : Theme.textPrimary)
            zones
            Text(weekText)
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
            ForEach(preview.warnings, id: \.self) { warning in
                Banner(symbol: "exclamationmark.triangle", message: warning.message, tone: .caution)
            }
        }
        .card()
    }

    private var weekText: String {
        let before = Int(preview.weekTSSBefore.rounded()), after = Int(preview.weekTSSAfter.rounded())
        return "Week \(before) → \(after) TSS of \(Int(preview.weekTarget.rounded())) planned"
    }

    private var deltaText: String {
        let tss = Int(preview.tssDelta.rounded()), minutes = preview.minutesDelta
        return "\(tss >= 0 ? "+" : "")\(tss) TSS · \(minutes >= 0 ? "+" : "")\(minutes) min"
    }

    private func side(_ label: String, _ side: CustomSwapPreview.Side) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Text(side.name).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(2)
            Text("\(Format.minutes(side.minutes)) · \(Format.tss(side.tss))").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            if side.isKey { Text("Hard day").font(.caption).foregroundStyle(Theme.warning) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Minutes per zone, planned and yours, with zones neither touches left out.
    private var zones: some View {
        let ceiling = max(1, (preview.planned.zoneSeconds + preview.replacement.zoneSeconds).max() ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(PowerZones.all) { zone in
                let planned = preview.planned.zoneSeconds[zone.index - 1], yours = preview.replacement.zoneSeconds[zone.index - 1]
                if planned + yours > 0 {
                    HStack(spacing: Theme.Spacing.sm) {
                        Text("Z\(zone.index)").font(.monoCaption).foregroundStyle(Theme.textSecondary).frame(width: 24, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            bar(planned, ceiling, Theme.zone(index: zone.index).opacity(0.35))
                            bar(yours, ceiling, Theme.zone(index: zone.index))
                        }
                        Text(minutesDelta(yours - planned)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Zone \(zone.index), \(zone.name): planned \(planned / 60) minutes, yours \(yours / 60) minutes")
                }
            }
        }
    }

    private func bar(_ seconds: Int, _ ceiling: Int, _ color: Color) -> some View {
        GeometryReader { proxy in
            Capsule().fill(color).frame(width: max(2, proxy.size.width * Double(seconds) / Double(ceiling)))
        }
        .frame(height: 6)
    }

    private func minutesDelta(_ seconds: Int) -> String {
        let minutes = Int((Double(seconds) / 60).rounded())
        return minutes == 0 ? "±0 min" : "\(minutes > 0 ? "+" : "")\(minutes) min"
    }
}

#Preview("Swap comparison") {
    let app = AppSession.preview()
    let workout = CustomWorkout(name: "VO2 fives", notation: "wu10 5x(5@112, 4@50) cd8")
    app.training.saveCustomWorkout(workout)
    let session = app.training.upcoming.first { $0.kind.isRide && !$0.isKey } ?? app.training.upcoming[0]
    return ScrollView {
        if let template = workout.template, let preview = app.training.swapPreview(template, for: session) {
            SwapComparisonCard(preview: preview).padding()
        }
    }
    .background(Theme.background)
    .environment(app)
}
