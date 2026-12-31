// Components/RiderListCard.swift
// Zephyr
//
// The riders round you in a ride, front to back: a dot in their kit's colour, name, W/kg and the gap to you in seconds,
// your own row filled, a thumbs-up a click away on a world rider's row, a
// slipstream badge with the drag it saves while you're on a wheel, the pacer's group you're in, how many ride on Aeolia,
// and your race rivals starred.

import SwiftUI
import ZephyrKit

struct RiderListCard: View {
    let standings: [GroupStanding]
    /// Your share of air drag saved; the badge shows from `shownDraft`, with the watts it saves at your speed.
    let draft: Double
    var draftWatts: Double?
    /// Glass over the ride's world; a plain card in the phone remote's scrolling list.
    var floating = true
    /// The pacer's group you're in, or the nearest pacer and how far off they are; an event's group ride leader.
    var pacerGroup: PacerGroupStatus?
    /// How many ride on Aeolia right now, you included.
    var ridingOnAeolia: Int?
    /// Each rider's kit colour by id, as the world dresses them.
    var kits: [Int: Color] = [:]
    /// Gives a world rider a thumbs-up; nil where there's none to give (an event's field, the phone).
    var thumbsUp: ((Int) -> Void)?
    @State private var hovered: Int?

    static let shownDraft = 0.05

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if let pacerGroup { PacerGroupLine(status: pacerGroup).font(floating ? .rowTitle : .caption.weight(.medium)) }
            HStack {
                if let ridingOnAeolia {
                    Label("\(ridingOnAeolia) riding on Aeolia", systemImage: "globe.europe.africa.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    Text("GROUP").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: Theme.Spacing.sm)
                if draft >= Self.shownDraft { DraftBadge(draft: draft, watts: draftWatts) }
            }
            .padding(.bottom, 2)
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
                    .frame(width: 320, alignment: .leading)
                    .hudPanel(in: RoundedRectangle(cornerRadius: Theme.Radius.glass, style: .continuous))
            } else {
                content.frame(maxWidth: .infinity, alignment: .leading).card()
            }
        }
    }

    private func row(_ rider: GroupStanding) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Circle()
                .fill(kits[rider.id] ?? Theme.textSecondary)
                .frame(width: 12, height: 12)
                .overlay(Circle().stroke(rider.isYou ? Theme.onAccent : Theme.surface, lineWidth: 2))
                .accessibilityHidden(true)
            if rider.isPacer {
                Image(systemName: "figure.outdoor.cycle").font(.caption).foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            if rider.isRival {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            Text(rider.name)
                .font(floating ? .body.weight(rider.isYou ? .bold : .medium) : rider.isYou ? .rowTitle.weight(.bold) : .rowTitle)
                .foregroundStyle(rider.isYou ? Theme.onAccent : Theme.textPrimary)
                .lineLimit(1)
            if let country = rider.country {
                Text(country).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: Theme.Spacing.xs)
            if let thumbsUp, !rider.isYou, hovered == rider.id {
                Button { thumbsUp(rider.id) } label: {
                    Image(systemName: "hand.thumbsup.fill").font(.caption).foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Give \(rider.name) a thumbs-up")
            }
            Text(String(format: "%.1f", rider.wattsPerKg))
                .font(.monoCaption)
                .foregroundStyle(rider.isYou ? Theme.onAccent.opacity(0.85) : Theme.textSecondary)
            Text(rider.isYou ? "" : Self.gap(rider.gapSeconds))
                .font(floating ? .metricSmall : .monoCaption)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: floating ? 50 : 44, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, floating ? 5 : 3)
        .background(rider.isYou ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .contentShape(Rectangle())
        .onHover { inside in hovered = inside ? rider.id : (hovered == rider.id ? nil : hovered) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(rider))
        .accessibilityActions {
            if let thumbsUp, !rider.isYou { Button("Give \(rider.name) a thumbs-up") { thumbsUp(rider.id) } }
        }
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
        let name = rider.country.map { "\(rider.name), \($0)" } ?? rider.name
        let who = rider.isPacer ? "\(name), pacer" : rider.isRival ? "\(name), your rival" : name
        return "\(who), \(effort), \(seconds) seconds \(rider.gapSeconds >= 0 ? "ahead" : "behind")"
    }
}

/// In a pacer's group: "In Ansel Hart's group" with their W/kg and how many ride in it; off them, who and how far:
/// "Ansel Hart +12s".
struct PacerGroupLine: View {
    let status: PacerGroupStatus

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: status.isIn ? "person.3.fill" : "figure.outdoor.cycle").accessibilityHidden(true)
            Text(Self.text(status)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: Theme.Spacing.xs)
            Text(String(format: "%.1f W/kg", status.wattsPerKg)).font(.monoCaption)
        }
        .foregroundStyle(status.isIn ? Theme.accent : Theme.textPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(status))
    }

    static func text(_ status: PacerGroupStatus) -> String {
        guard status.isIn else { return "\(status.name) \(RiderListCard.gap(status.gapSeconds))" }
        return status.riders > 1 ? "In \(status.name)'s group · \(status.riders)" : "In \(status.name)'s group"
    }

    static func accessibilityLabel(_ status: PacerGroupStatus) -> String {
        let pace = String(format: "%.1f watts per kilo", status.wattsPerKg)
        guard !status.isIn else {
            return "In \(status.name)'s group, \(pace)" + (status.riders > 1 ? ", \(status.riders) riders" : "")
        }
        let seconds = Int(abs(status.gapSeconds).rounded())
        return "\(status.name), \(pace), \(seconds) seconds \(status.gapSeconds >= 0 ? "ahead" : "behind")"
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

    static let pacerPreview: [GroupStanding] = [
        .init(id: 902, name: "Marit Dahl", wattsPerKg: 2.8, gapSeconds: 1.4, isYou: false, isPacer: true, country: "NO"),
        .init(id: 31, name: "Joost Verhagen", wattsPerKg: 2.8, gapSeconds: 0.6, isYou: false, country: "NL"),
        .init(id: 0, name: "You", wattsPerKg: 2.7, gapSeconds: 0, isYou: true),
        .init(id: 48, name: "Ines Duarte", wattsPerKg: 2.6, gapSeconds: -0.3, isYou: false, country: "PT"),
        .init(id: 112, name: "Kenji Morita", wattsPerKg: 2.7, gapSeconds: -0.8, isYou: false, country: "JP")
    ]
}

extension GroupStanding {
    static let previewKits: [Int: Color] = [902: Theme.World.kit(.mint), 31: Theme.World.kits[1], 0: Theme.World.jersey,
                                            48: Theme.World.kits[3], 112: Theme.World.kits[0]]
}

extension PacerGroupStatus {
    static let preview = PacerGroupStatus(pacerId: 902, name: "Marit Dahl", country: "NO", wattsPerKg: 2.8, riders: 12,
                                          gapSeconds: 1.4, isIn: true)
}

#Preview("Rider list, drafting") {
    RiderListCard(standings: GroupStanding.preview, draft: 0.34, draftWatts: 94)
        .padding()
        .background(Theme.World.sky)
}

#Preview("Rider list, in a pacer's group") {
    VStack(spacing: Theme.Spacing.md) {
        RiderListCard(standings: GroupStanding.pacerPreview, draft: 0.31, draftWatts: 52, pacerGroup: .preview, ridingOnAeolia: 72,
                      kits: GroupStanding.previewKits, thumbsUp: { _ in })
        RiderListCard(standings: GroupStanding.preview, draft: 0.0,
                      pacerGroup: PacerGroupStatus(pacerId: 902, name: "Marit Dahl", country: "NO", wattsPerKg: 2.8, riders: 12,
                                                   gapSeconds: 12, isIn: false),
                      ridingOnAeolia: 68)
    }
    .padding()
    .background(Theme.World.sky)
}

#Preview("Rider list, in the wind") {
    RiderListCard(standings: GroupStanding.preview.filter { $0.gapSeconds <= 0 }, draft: 0.01)
        .padding()
        .background(Theme.World.sky)
}
