// Components/PacePartnerPicker.swift
// Zephyr
//
// Who to ride with in Zephyr Ride: the group alone or a pace partner from your zones, or for a steady session ERG or
// its target on a pace partner's wheel over the road.

import SwiftUI
import ZephyrKit

struct PacePartnerPicker: View {
    let partners: [PacePartner]
    let selected: PacePartner?
    /// A workout's alternative to the partner is ERG; a ride's is the group on its own.
    let isWorkout: Bool
    let choose: (PacePartner?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Ride with").font(.headline).foregroundStyle(Theme.textPrimary)
            Text(isWorkout
                 ? "Hold the session's target on a pace partner's wheel over the road instead of ERG: the trainer rides the gradient."
                 : "A pace partner holds one W/kg on any road, flat or climb. Stay on their wheel to ride that zone; a group rides with them.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: Theme.Spacing.sm)], alignment: .leading,
                      spacing: Theme.Spacing.sm) {
                option(nil, title: isWorkout ? "ERG" : "The group", detail: isWorkout ? "Trainer holds the target" : "No pace partner",
                       symbol: isWorkout ? "bolt.fill" : "person.3.fill")
                ForEach(partners) { partner in
                    option(partner, title: partner.name, detail: Self.detail(partner), symbol: "figure.outdoor.cycle")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    static func detail(_ partner: PacePartner) -> String {
        let pace = partner.isWorkoutTarget ? "Session target" : partner.pace.title
        return "\(pace) · \(String(format: "%.1f", partner.wattsPerKg)) W/kg"
    }

    private func option(_ partner: PacePartner?, title: String, detail: String, symbol: String) -> some View {
        // A partner picked for another kind of ride doesn't ride this one: it's the group (or ERG) then.
        let isSelected = partner.map { $0.id == selected?.id } ?? !partners.contains { $0.id == selected?.id }
        return Button { choose(partner) } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: symbol).foregroundStyle(isSelected ? Theme.onAccent : Theme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(detail).font(.monoCaption).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? Theme.onAccent : Theme.textPrimary)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .background(isSelected ? Theme.accent : Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("Ride with, a route") {
    let partners = PacePartner.partners(ftp: 260, kg: 72)
    PacePartnerPicker(partners: partners, selected: partners[1], isWorkout: false) { _ in }
        .padding()
        .frame(width: 720)
        .background(Theme.background)
}

#Preview("Ride with, a steady session") {
    PacePartnerPicker(partners: [PacePartner(name: "Ansel Hart", wattsPerKg: 2.4, pace: .endurance, isWorkoutTarget: true)],
                      selected: nil, isWorkout: true) { _ in }
        .padding()
        .frame(width: 720)
        .background(Theme.background)
}
