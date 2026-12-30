// Components/PacerPicker.swift
// Zephyr
//
// Ride with a pacer: the six pacers of Aeolia's ladder, each with their country, W/kg, the route they ride all day,
// their pace for you and their kit's colour. Picking one starts the ride in their group where they are right now.

import SwiftUI
import ZephyrKit

struct PacerPicker: View {
    let pacers: [Pacer]
    var title = "Ride with a pacer"
    var detail = "Each pacer rides their own route all day at one W/kg, a group on their wheel. You start at the back of "
        + "their group where they are right now; holding on is up to you."
    let start: (Pacer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: Theme.Spacing.sm)], alignment: .leading,
                      spacing: Theme.Spacing.sm) {
                ForEach(pacers) { pacer in
                    PacerButton(pacer: pacer) { start(pacer) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// One pacer to start with: their kit's colour, name and country, W/kg, route and zone for you.
struct PacerButton: View {
    let pacer: Pacer
    let start: () -> Void

    private var routeName: String { EngineRoutes.route(id: pacer.routeID)?.name ?? pacer.routeID }
    private var paint: RiderLook.Paint { RiderLook.pacerPaints[max(0, min(pacer.look, RiderLook.pacerPaints.count - 1))] }

    var body: some View {
        Button(action: start) {
            HStack(spacing: Theme.Spacing.sm) {
                Circle().fill(Theme.World.kit(paint)).frame(width: 12, height: 12).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text(pacer.name).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(pacer.country).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    }
                    Text("\(String(format: "%.1f", pacer.wattsPerKg)) W/kg · \(routeName)").font(.monoCaption).lineLimit(1)
                    Text(Self.zoneLine(pacer)).font(.caption).foregroundStyle(pacer.suggested ? Theme.accent : Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.caption).foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ride with \(pacer.name), \(pacer.country), \(String(format: "%.1f", pacer.wattsPerKg)) watts per kilo "
            + "on \(routeName), \(Self.zoneLine(pacer))")
    }

    static func zoneLine(_ pacer: Pacer) -> String {
        pacer.suggested ? "\(pacer.zone) for you · fits this session" : "\(pacer.zone) for you"
    }
}

extension Pacer {
    /// The ladder as a 260 W, 72 kg rider sees it.
    static let preview: [Pacer] = [
        Pacer(id: 900, name: "Wren Calloway", country: "NL", wattsPerKg: 1.5, routeID: "polder-ring", look: 0, zone: "Recovery"),
        Pacer(id: 901, name: "Ansel Hart", country: "GB", wattsPerKg: 2.2, routeID: "harbour-loop", look: 1, zone: "Endurance"),
        Pacer(id: 902, name: "Marit Dahl", country: "NO", wattsPerKg: 2.8, routeID: "windmill-run", look: 2, zone: "Tempo"),
        Pacer(id: 903, name: "Oren Vale", country: "US", wattsPerKg: 3.3, routeID: "ridgeway", look: 3, zone: "Threshold"),
        Pacer(id: 904, name: "Juno Pell", country: "BE", wattsPerKg: 3.8, routeID: "lighthouse-loop", look: 4, zone: "VO2max"),
        Pacer(id: 905, name: "Tavi Rook", country: "IT", wattsPerKg: 4.3, routeID: "col-du-vent", look: 5, zone: "Anaerobic")
    ]
}

#Preview("Ride with a pacer") {
    VStack(spacing: Theme.Spacing.lg) {
        PacerPicker(pacers: Pacer.preview) { _ in }
        PacerPicker(pacers: [Pacer(id: 901, name: "Ansel Hart", country: "GB", wattsPerKg: 2.2, routeID: "harbour-loop", look: 1,
                                   zone: "Endurance", suggested: true)],
                    title: "Ride it with a pacer",
                    detail: "Ride the session on the road in Ansel Hart's group instead of ERG; the workout still shows and counts.") { _ in }
    }
    .padding()
    .frame(width: 760)
    .background(Theme.background)
}
