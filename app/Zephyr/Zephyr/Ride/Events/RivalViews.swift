// Ride/Events/RivalViews.swift
// Zephyr
//
// Rivals in a race: picked from the field by strength next to yours, in the pen or on the road, then followed on the
// race card and in the result.

import SwiftUI
import ZephyrKit

/// The field offered as rivals: you and your W/kg at FTP, your rivals, then quick picks around you, easier and faster.
struct RivalPicker: View {
    let picks: RivalPicks
    let toggle: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RIVALS").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Text("You · \(String(format: "%.1f", picks.yourWattsPerKg)) W/kg at FTP").font(.headline).foregroundStyle(Theme.textPrimary)
            }
            if !picks.rivals.isEmpty { section("Your rivals", picks.rivals) }
            Text("Quick picks").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            section("Around me", picks.around)
            section("Easier", picks.easier)
            section("Faster", picks.faster)
        }
        .padding(Theme.Spacing.md)
        .frame(width: 300, alignment: .leading)
    }

    @ViewBuilder
    private func section(_ title: String, _ riders: [RivalPick]) -> some View {
        if !riders.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(Theme.textSecondary)
                ForEach(riders) { rider in row(rider) }
            }
        }
    }

    private func row(_ rider: RivalPick) -> some View {
        Button { toggle(rider.id) } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: rider.isRival ? "star.fill" : "star")
                    .foregroundStyle(rider.isRival ? Theme.accent : Theme.textSecondary)
                Text(rider.name).foregroundStyle(Theme.textPrimary).lineLimit(1)
                if let category = rider.category { Text(category.rawValue).font(.monoCaption).foregroundStyle(Theme.textSecondary) }
                Spacer(minLength: Theme.Spacing.xs)
                Text(String(format: "%.1f", rider.wattsPerKg)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            .font(.callout)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(rider.name), \(String(format: "%.1f", rider.wattsPerKg)) watts per kilo at FTP")
        .accessibilityValue(rider.isRival ? "Your rival" : "Not a rival")
        .accessibilityHint(rider.isRival ? "Lets them go as a rival" : "Picks them as a rival")
    }
}

/// "Rivals" on the pen and race cards: opens the picker over the ride.
struct RivalsButton: View {
    let ride: ZephyrRideSession
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            Label(ride.rivalIDs.isEmpty ? "Pick rivals" : "Rivals · \(ride.rivalIDs.count)", systemImage: "star.circle")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityLabel(ride.rivalIDs.isEmpty ? "Pick rivals" : "Rivals, \(ride.rivalIDs.count) picked")
        .popover(isPresented: $picking) {
            if let picks = ride.rivalPicks { RivalPicker(picks: picks) { ride.toggleRival($0) } }
        }
    }
}

/// Your rivals on the race card: place and gap, starred.
struct RivalGapRows: View {
    let rivals: [RivalGap]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(rivals) { rival in
                HStack(spacing: Theme.Spacing.xs) {
                    Image(systemName: "star.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                    Text(rival.name).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Text(EventResult.ordinal(rival.place)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: Theme.Spacing.xs)
                    Text(RiderListCard.gap(rival.gapSeconds)).font(.monoCaption).foregroundStyle(Theme.textPrimary)
                }
                .font(.caption)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Rival \(rival.name), \(EventResult.ordinal(rival.place)), "
                    + "\(Int(abs(rival.gapSeconds).rounded())) seconds \(rival.gapSeconds >= 0 ? "ahead" : "behind")")
            }
        }
    }
}

/// "You beat Ines Duarte: 4th to 9th", or "Ines Duarte beat you: 2nd to 4th"; only once you're over the line.
struct RivalOutcomeRows: View {
    let result: EventResult

    var body: some View {
        if let place = result.place {
            ForEach(Array((result.rivals ?? []).enumerated()), id: \.offset) { _, rival in
                Label(Self.line(rival, yourPlace: place), systemImage: rival.beaten ? "star.fill" : "star")
                    .font(.subheadline.weight(rival.beaten ? .semibold : .regular))
                    .foregroundStyle(rival.beaten ? Theme.accent : Theme.textSecondary)
            }
        }
    }

    static func line(_ rival: EventResult.Rival, yourPlace: Int) -> String {
        let yours = EventResult.ordinal(yourPlace)
        guard let theirs = rival.place.map(EventResult.ordinal) else { return "You beat \(rival.name) to the line: \(yours)" }
        return rival.beaten ? "You beat \(rival.name): \(yours) to \(theirs)" : "\(rival.name) beat you: \(theirs) to \(yours)"
    }
}

extension RivalPicks {
    static let preview = RivalPicks(
        yourWattsPerKg: 3.2,
        around: [.init(id: 3, name: "Ines Duarte", wattsPerKg: 3.2, category: .c, isRival: true),
                 .init(id: 5, name: "Kenji Morita", wattsPerKg: 3.1, category: .c, isRival: false)],
        easier: [.init(id: 8, name: "Hana Novak", wattsPerKg: 2.9, category: .c, isRival: false)],
        faster: [.init(id: 2, name: "Emre Aslan", wattsPerKg: 3.5, category: .b, isRival: false)],
        rivals: [.init(id: 3, name: "Ines Duarte", wattsPerKg: 3.2, category: .c, isRival: true)])
}

#Preview("Rival picker") {
    RivalPicker(picks: .preview) { _ in }
        .background(Theme.background)
}

#Preview("Rivals on the card and in the result") {
    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
        RivalGapRows(rivals: [.init(id: 3, name: "Ines Duarte", place: 7, gapSeconds: 3.2),
                              .init(id: 2, name: "Emre Aslan", place: 12, gapSeconds: -14)])
        RivalOutcomeRows(result: EventResult(eventID: "e", kind: .race, name: "Harbour Crit City", place: 4, fieldSize: 31,
                                             rivals: [.init(name: "Ines Duarte", place: 9, beaten: true),
                                                      .init(name: "Emre Aslan", place: 2, beaten: false)]))
    }
    .padding()
    .frame(width: 300)
    .background(Theme.background)
}
