// Ride/FreeRideCard.swift
// Zephyr
//
// Free ride on the route picker: carries on where the last free ride ended, with Market Square one click away.

import SwiftUI
import ZephyrKit

struct FreeRideCard: View {
    /// The road the last free ride ended on; nil starts in Market Square.
    let lastRoad: String?
    let start: (_ fromMarketSquare: Bool) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button { start(false) } label: {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "map").font(.title2).foregroundStyle(Theme.accent).frame(width: 36).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Free ride").font(.headline).foregroundStyle(Theme.textPrimary)
                        Text(subtitle).font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "play.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(lastRoad.map { "Free ride from \($0), where your last one ended" } ?? "Free ride round the island")
            if lastRoad != nil {
                Button("Market Square", systemImage: "building.columns") { start(true) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Free ride from Market Square")
            }
        }
        .card()
    }

    private var subtitle: String {
        if let lastRoad { return "Carry on from \(lastRoad), where your last free ride ended: pick your turn at each junction." }
        return "Roam Aeolia from Market Square: pick your turn at each junction with the arrow keys."
    }
}

#Preview("Free ride, carrying on") {
    VStack {
        FreeRideCard(lastRoad: "Canal Road") { _ in }
        FreeRideCard(lastRoad: nil) { _ in }
    }
    .padding()
    .frame(width: 560)
    .background(Theme.background)
}
