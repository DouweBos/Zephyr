// Components/RidePartnerMenu.swift
// Zephyr
//
// Changing pace partner mid-ride from the controls: a glass button opening the zone partners, the current one ticked.

import SwiftUI
import ZephyrKit

struct RidePartnerMenu: View {
    let partners: [PacePartner]
    let current: PacePartnerStatus?
    let choose: (PacePartner.Pace) -> Void

    var body: some View {
        Menu {
            Section("Ride with") {
                ForEach(partners) { partner in
                    Button { choose(partner.pace) } label: {
                        let title = "\(partner.name), \(partner.pace.title) \(String(format: "%.1f", partner.wattsPerKg)) W/kg"
                        if partner.name == current?.name { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                }
            }
        } label: {
            GlassIcon(symbol: "figure.outdoor.cycle", tint: nil, isOn: current != nil, size: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Pace partner")
        .accessibilityValue(current?.name ?? "None")
    }
}

#Preview("Ride partner menu") {
    RidePartnerMenu(partners: PacePartner.partners(ftp: 250, kg: 70),
                    current: PacePartnerStatus(name: "Ansel Hart", wattsPerKg: 2.4, gapSeconds: 0), choose: { _ in })
        .padding()
        .background(Theme.World.cover)
}
