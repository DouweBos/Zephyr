// Components/RiderListCard.swift
// Zephyr
//
// The riders round you in a ride, front to back: name, W/kg and the gap to you in seconds, your own row lit, a
// slipstream badge with the drag it saves while you're on a wheel, whether you're with your pace partner, and your
// race rivals starred.

import SwiftUI
import ZephyrKit

struct RiderListCard: View {
    let standings: [GroupStanding]
    /// Your share of air drag saved; the badge shows from `shownDraft`, with the watts it saves at your speed.
    let draft: Double
    var draftWatts: Double?
    /// Glass over the ride's world; a plain card in the phone remote's scrolling list.
    var floating = true
    /// Riding with a pace partner: in their group, or how far off they are.
    var partner: PacePartnerStatus?

    static let shownDraft = 0.05

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text("GROUP").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: Theme.Spacing.sm)
                if draft >= Self.shownDraft { DraftBadge(draft: draft, watts: draftWatts) }
            }
            if let partner { PartnerHint(status: partner) }
            ForEach(standings) { rider in
                row(rider)
            }
        }
        .modifier(Surface(floating: floating))
    }

    private struct Surface: ViewModifier {
        let floating: Bool

        func body(content: Content) -> some View {
            if floating {
                content
                    .padding(Theme.Spacing.md)
                    .frame(width: 236, alignment: .leading)
                    .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
            } else {
                content.frame(maxWidth: .infinity, alignment: .leading).card()
            }
        }
    }

    private func row(_ rider: GroupStanding) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            if rider.isPacePartner {
                Image(systemName: "figure.outdoor.cycle").font(.caption).foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            if rider.isRival {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            Text(rider.name)
                .font(rider.isYou ? .rowTitle.weight(.semibold) : .rowTitle)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: Theme.Spacing.xs)
            Text(String(format: "%.1f", rider.wattsPerKg))
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
            Text(rider.isYou ? "" : Self.gap(rider.gapSeconds))
                .font(.monoCaption)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 3)
        .background(rider.isYou ? Theme.selectionFill : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(rider))
    }

    /// "+4s" ahead of you, "−12s" behind, "0s" level, minutes past a minute.
    static func gap(_ seconds: Double) -> String {
        let whole = Int(abs(seconds).rounded())
        guard whole > 0 else { return "0s" }
        let sign = seconds >= 0 ? "+" : "−"
        return whole < 60 ? "\(sign)\(whole)s" : "\(sign)\(whole / 60):\(String(format: "%02d", whole % 60))"
    }

    static func accessibilityLabel(_ rider: GroupStanding) -> String {
        let effort = String(format: "%.1f watts per kilo", rider.wattsPerKg)
        guard !rider.isYou else { return "You, \(effort)" }
        let seconds = Int(abs(rider.gapSeconds).rounded())
        let who = rider.isPacePartner ? "\(rider.name), pace partner" : rider.isRival ? "\(rider.name), your rival" : rider.name
        return "\(who), \(effort), \(seconds) seconds \(rider.gapSeconds >= 0 ? "ahead" : "behind")"
    }
}

/// With your pace partner: "In Ansel Hart's group"; off them, who and how far: "Ansel Hart +12s".
struct PartnerHint: View {
    let status: PacePartnerStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: status.isWith ? "person.3.fill" : "figure.outdoor.cycle").accessibilityHidden(true)
                Text(Self.text(status)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: Theme.Spacing.xs)
                Text(String(format: "%.1f W/kg", status.wattsPerKg)).font(.monoCaption)
            }
            // Dropped: they ease up so you can get back on; the power to close the gap is still yours.
            if status.isWaiting, !status.isWith {
                Label("Easing up so you can get back on", systemImage: "arrow.uturn.backward")
                    .font(.caption2)
                    .foregroundStyle(Theme.warning)
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(status.isWith ? Theme.accent : Theme.textPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(status))
    }

    static func text(_ status: PacePartnerStatus) -> String {
        status.isWith ? "In \(status.name)'s group" : "\(status.name) \(RiderListCard.gap(status.gapSeconds))"
    }

    static func accessibilityLabel(_ status: PacePartnerStatus) -> String {
        let pace = String(format: "%.1f watts per kilo", status.wattsPerKg)
        guard !status.isWith else { return "In pace partner \(status.name)'s group, \(pace)" }
        let seconds = Int(abs(status.gapSeconds).rounded())
        let waiting = status.isWaiting ? ", easing up so you can get back on" : ""
        return "Pace partner \(status.name), \(pace), \(seconds) seconds \(status.gapSeconds >= 0 ? "ahead" : "behind")\(waiting)"
    }
}

/// You're on a wheel: the slipstream, the share of drag it saves and what that's worth in watts at your speed.
struct DraftBadge: View {
    let draft: Double
    var watts: Double?

    private var percent: Int { Int((draft * 100).rounded()) }
    private var saved: Int? { watts.map { Int($0.rounded()) } }

    var body: some View {
        Label(saved.map { "\(percent)% · \($0) W saved" } ?? "\(percent)%", systemImage: "wind")
            .font(.monoCaption)
            .foregroundStyle(Theme.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityLabel("Drafting, saving \(percent) percent of the drag" + (saved.map { ", \($0) watts" } ?? ""))
    }
}

extension GroupStanding {
    static let preview: [GroupStanding] = [
        .init(id: 4, name: "Lena Ostrow", wattsPerKg: 3.4, gapSeconds: 2.6, isYou: false),
        .init(id: 1, name: "Joost Verhagen", wattsPerKg: 2.9, gapSeconds: 1.2, isYou: false),
        .init(id: 3, name: "Ines Duarte", wattsPerKg: 2.7, gapSeconds: 0.3, isYou: false, isRival: true),
        .init(id: 0, name: "You", wattsPerKg: 2.8, gapSeconds: 0, isYou: true),
        .init(id: 2, name: "Kenji Morita", wattsPerKg: 2.5, gapSeconds: -0.4, isYou: false),
        .init(id: 5, name: "Freya Holm", wattsPerKg: 2.6, gapSeconds: -1.1, isYou: false),
        .init(id: 6, name: "Oskar Brandt", wattsPerKg: 1.9, gapSeconds: -14.8, isYou: false),
        .init(id: 7, name: "Hana Novak", wattsPerKg: 2.2, gapSeconds: -73, isYou: false)
    ]

    static let partnerPreview: [GroupStanding] = [
        .init(id: 9, name: "Ansel Hart", wattsPerKg: 2.5, gapSeconds: 0.4, isYou: false, isPacePartner: true),
        .init(id: 0, name: "You", wattsPerKg: 2.4, gapSeconds: 0, isYou: true),
        .init(id: 1, name: "Joost Verhagen", wattsPerKg: 2.3, gapSeconds: -0.3, isYou: false),
        .init(id: 3, name: "Ines Duarte", wattsPerKg: 2.2, gapSeconds: -0.5, isYou: false)
    ]
}

#Preview("Rider list, drafting") {
    RiderListCard(standings: GroupStanding.preview, draft: 0.34, draftWatts: 94)
        .padding()
        .background(Theme.World.sky)
}

#Preview("Rider list, with a pace partner") {
    VStack(spacing: Theme.Spacing.md) {
        RiderListCard(standings: GroupStanding.partnerPreview, draft: 0.31, draftWatts: 52,
                      partner: PacePartnerStatus(name: "Ansel Hart", wattsPerKg: 2.5, gapSeconds: 0.4))
        RiderListCard(standings: GroupStanding.partnerPreview, draft: 0.0,
                      partner: PacePartnerStatus(name: "Ansel Hart", wattsPerKg: 2.5, gapSeconds: 12, isWaiting: true))
    }
    .padding()
    .background(Theme.World.sky)
}

#Preview("Rider list, in the wind") {
    RiderListCard(standings: GroupStanding.preview.filter { $0.gapSeconds <= 0 }, draft: 0.01)
        .padding()
        .background(Theme.World.sky)
}
