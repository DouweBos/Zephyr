// Components/SegmentRaceViews.swift
// Zephyr
//
// Racing a segment's leaderboard: the head-to-head with the next rider ahead before the line, and your place at it.

import SwiftUI

extension SegmentFormat {
    /// "20/75": your place on the leaderboard over its size, when there is one.
    static func boardPlace(_ place: SegmentPlace?) -> String? {
        guard let place, let at = place.place, let size = place.size else { return nil }
        return "\(at)/\(size)"
    }
}

/// Your place on the leaderboard in the result, with the trophy when it's a PR.
struct SegmentBoardPlace: View {
    let text: String
    let isRecord: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            if isRecord { Image(systemName: "trophy.fill").accessibilityHidden(true) }
            Text(isRecord ? "PR · \(text)" : text).font(.monoCaption)
        }
        .fixedSize()
        .foregroundStyle(isRecord ? Theme.success : Theme.textSecondary)
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.textPrimary.opacity(0.08), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRecord ? "Personal record, \(text) on the leaderboard" : "\(text) on the leaderboard")
    }
}

/// Before the line, under the live card: you against the next rider ahead on the leaderboard, on your projected time.
struct SegmentHeadToHeadCard: View {
    let race: SegmentHeadToHead
    var compact = false

    private var isAhead: Bool { race.gap < 0 }
    private var gapColor: Color { isAhead ? Theme.success : Theme.warning }

    var body: some View {
        Group {
            if compact {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "person.2.fill").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                    Text(race.name).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Text(SegmentFormat.delta(race.gap)).font(.monoCaption).foregroundStyle(gapColor)
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
                .rideSurface(in: Capsule())
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack {
                        Text(isAhead ? "BEATING" : "CHASING").font(.sectionLabel).tracking(1.5).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text("\(SegmentFormat.ordinal(race.place)) of \(race.size)").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    }
                    row(name: race.name, seconds: race.seconds, emphasis: false)
                    row(name: "You", seconds: race.eta, emphasis: true)
                }
                .padding(Theme.Spacing.md)
                .frame(width: 260, alignment: .leading)
                .rideSurface()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func row(name: String, seconds: Double, emphasis: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
            Text(name).font(.subheadline.weight(emphasis ? .semibold : .regular))
                .foregroundStyle(emphasis ? Theme.accent : Theme.textPrimary).lineLimit(1)
            Spacer()
            if emphasis { Text(SegmentFormat.delta(race.gap)).font(.monoCaption).foregroundStyle(gapColor) }
            Text(SegmentFormat.time(seconds)).font(.monoCaption).foregroundStyle(Theme.textPrimary)
        }
    }

    private var accessibilityText: String {
        let gap = String(format: "%.1f seconds", abs(race.gap))
        return "\(isAhead ? "Beating" : "Chasing") \(race.name), \(gap) \(isAhead ? "ahead" : "behind"), on course for "
            + "\(SegmentFormat.ordinal(race.place)) of \(race.size)"
    }
}

extension SegmentHeadToHead {
    static let preview = SegmentHeadToHead(name: "Mara Kessel", seconds: 362, eta: 365.2, gap: 3.2, place: 21, size: 75)
}

#Preview("Segment head-to-head") {
    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
        SegmentHeadToHeadCard(race: .preview)
        SegmentHeadToHeadCard(race: SegmentHeadToHead(name: "Joost Verhagen", seconds: 380, eta: 371, gap: -9, place: 1, size: 75))
        SegmentHeadToHeadCard(race: .preview, compact: true)
        SegmentBoardPlace(text: "20/75", isRecord: true)
    }
    .padding()
    .background(Theme.World.sky)
}
