// Ride/Lobby/Challenges/ChallengeCard.swift
// Zephyr
//
// One community challenge: what it is, your progress, how many take part and the days left, with Join and, for a
// Route or Climb of the Week, Ride it.

import SwiftUI
import ZephyrKit

struct ChallengeCard: View {
    let challenge: WorldChallenges.Challenge
    let now: Date
    /// The server can't be reached: the seeded challenge with no progress or joining.
    var offline = false
    var joining = false
    var join: (() -> Void)?
    var ride: (() -> Void)?

    private var done: Bool { challenge.rider?.completedAt != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: Self.symbol(challenge.kind))
                    .font(.headline)
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 32, height: 32)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                    .accessibilityHidden(true)
                Text(Self.label(challenge)).font(.sectionLabel).foregroundStyle(Theme.accent)
                Spacer(minLength: 0)
                if done {
                    Label("Done", systemImage: "checkmark.seal.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.success)
                }
            }
            Text(challenge.title).font(.cardTitle).foregroundStyle(Theme.textPrimary)
            Text(challenge.detail).font(.caption).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            progress
            Label(Self.people(challenge, now: now), systemImage: "person.2.fill")
                .font(.monoCaption).foregroundStyle(Theme.textSecondary)
            actions
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.accessibilityText(challenge, now: now, offline: offline))
    }

    @ViewBuilder private var progress: some View {
        if let rider = challenge.rider, let share = challenge.share {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: share).tint(done ? Theme.success : Theme.accent).accessibilityHidden(true)
                HStack {
                    Text(Self.progressText(challenge, value: rider.value)).font(.monoCaption).foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 0)
                    if let best = rider.bestSeconds {
                        Text("Best \(Format.clock(best))").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        } else if offline {
            Text("Your progress shows once Zephyr can reach its server.").font(.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var actions: some View {
        if join != nil || ride != nil {
            HStack(spacing: Theme.Spacing.sm) {
                if let ride {
                    Button("Ride it", systemImage: "play.fill", action: ride)
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("Ride \(challenge.title)")
                }
                if challenge.rider?.joined == true {
                    Label("Joined", systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                } else if joining {
                    ProgressView().controlSize(.small).accessibilityLabel("Joining \(challenge.title)")
                } else if let join, !offline {
                    Button("Join", action: join).buttonStyle(.bordered).accessibilityLabel("Join \(challenge.title)")
                }
            }
            .controlSize(.small)
        }
    }

    static func symbol(_ kind: WorldChallenges.Challenge.Kind) -> String {
        switch kind {
        case .distance: "road.lanes"
        case .route: "map.fill"
        case .climb: "mountain.2.fill"
        }
    }

    static func label(_ challenge: WorldChallenges.Challenge) -> String {
        switch challenge.kind {
        case .distance: challenge.id.hasPrefix("year-end") ? "YEAR'S END" : "THIS WEEK"
        case .route: "ROUTE OF THE WEEK"
        case .climb: "CLIMB OF THE WEEK"
        }
    }

    /// "312 of 500 km", "1 of 1 lap", "0 of 1 ascent".
    static func progressText(_ challenge: WorldChallenges.Challenge, value: Double) -> String {
        let target = Int(challenge.target)
        switch challenge.unit {
        case .km: return "\(Int(value.rounded(.down))) of \(target) km"
        case .laps: return "\(Int(value)) of \(target) \(target == 1 ? "lap" : "laps")"
        case .ascents: return "\(Int(value)) of \(target) \(target == 1 ? "ascent" : "ascents")"
        }
    }

    /// "1,210 riders · 3 days left", or "Last day".
    static func people(_ challenge: WorldChallenges.Challenge, now: Date) -> String {
        let days = challenge.daysLeft(at: now)
        let left = days <= 1 ? "Last day" : "\(days) days left"
        return "\(challenge.participants.formatted()) riders · \(left)"
    }

    static func accessibilityText(_ challenge: WorldChallenges.Challenge, now: Date, offline: Bool) -> String {
        var parts = [label(challenge).capitalized, challenge.title, challenge.detail]
        if let rider = challenge.rider { parts.append(progressText(challenge, value: rider.value)) }
        if challenge.rider?.completedAt != nil { parts.append("done") }
        parts.append(people(challenge, now: now))
        return parts.joined(separator: ", ")
    }
}

#Preview("Challenge cards") {
    let now = Date(timeIntervalSince1970: 1_798_722_000)
    let week = WorldChallenges.preview.challenges
    return VStack(spacing: Theme.Spacing.md) {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            ChallengeCard(challenge: week[0], now: now, join: {})
            ChallengeCard(challenge: week[1], now: now, join: {}, ride: {})
            ChallengeCard(challenge: week[2], now: now, joining: true, join: {}, ride: {})
        }
        ChallengeCard(challenge: WorldChallenges.seeded(at: 1_798_722_000).challenges[2], now: now, offline: true, join: {}, ride: {})
            .frame(width: 300)
    }
    .padding()
    .frame(width: 960)
    .background(Theme.background)
}
