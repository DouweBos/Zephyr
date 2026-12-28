// Ride/Events/EventResultCard.swift
// Zephyr
//
// An event in the ride's summary: your place and your category's, the time and the gap, the points, and the results.

import SwiftUI
import ZephyrKit

struct EventResultCard: View {
    let result: EventResult

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label(result.name, systemImage: result.kind.symbol).font(.headline).foregroundStyle(Theme.textPrimary)
            if result.kind == .race {
                // Wraps on the companion's width; one row on the Mac's summary.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: Theme.Spacing.lg, alignment: .leading)], alignment: .leading,
                          spacing: Theme.Spacing.md) {
                    MetricTile(label: "Place", value: result.placeLine ?? "Not finished")
                    if let line = result.categoryLine { MetricTile(label: "Category", value: line) }
                    if let gap = result.gapSeconds { MetricTile(label: "Behind the winner", value: gap < 0.5 ? "Won" : "+\(Int(gap.rounded())) s") }
                    MetricTile(label: "Sprint points", value: "\(result.sprintPoints)")
                    MetricTile(label: "KOM points", value: "\(result.komPoints)")
                }
                RivalOutcomeRows(result: result)
                ForEach(result.jerseys ?? [], id: \.self) { jersey in
                    Label(jersey == .sprint ? "Sprint jersey: the most sprint points" : "KOM jersey: the most KOM points",
                          systemImage: "tshirt.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(jersey == .sprint ? Theme.zone(index: 6) : Theme.zone(index: 5))
                }
                ForEach(result.rows) { row in EventResultRow(row: row) }
            } else if let left = result.leftAfterSeconds {
                Label("Left the event after \(Format.clock(Int(left))), off the front past the fence, and rode on free.",
                      systemImage: "arrow.uturn.right")
                    .font(.subheadline)
                    .foregroundStyle(Theme.warning)
            } else {
                Text(result.seconds == nil ? "Ridden with \(result.fieldSize - 1) others." : "Finished with \(result.fieldSize - 1) others.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let bottles = result.stickyBottles, bottles > 0 {
                Label(bottles == 1 ? "Caught back on once with the sticky bottle" : "Caught back on \(bottles) times with the sticky bottle",
                      systemImage: "waterbottle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(Theme.Spacing.md)
        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
    }
}

#Preview("Event result") {
    EventResultCard(result: EventResult(
        eventID: "e", kind: .race, name: "Harbour Crit City", place: 4, fieldSize: 31, category: .c, categoryPlace: 3, categorySize: 22,
        seconds: 1460, gapSeconds: 6, sprintPoints: 8, komPoints: 4,
        rows: [.init(place: 1, name: "Ines Duarte", category: .c, seconds: 1454, sprintPoints: 18),
               .init(place: 2, name: "Emre Aslan", category: .b, seconds: 1454),
               .init(place: 4, name: "You", category: .c, seconds: 1460, sprintPoints: 8, komPoints: 4, isYou: true)],
        jerseys: [.kom], rivals: [.init(name: "Emre Aslan", place: 2, beaten: false)]))
        .padding()
        .frame(width: 720)
}

#Preview("Event result, left at the fence") {
    var result = EventResult(eventID: "g", kind: .groupRide, name: "Coastal Coffee Ride", place: nil, fieldSize: 24)
    result.leftAfterSeconds = 1_450
    result.stickyBottles = 1
    return EventResultCard(result: result)
        .padding()
        .frame(width: 720)
}
