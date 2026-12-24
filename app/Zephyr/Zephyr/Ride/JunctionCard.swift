// Ride/JunctionCard.swift
// Zephyr
//
// Riding free: the junction coming up and which way the rider will go there, changeable with a tap or the arrows.

import SwiftUI
import ZephyrKit

struct JunctionCard: View {
    let name: String
    let metres: Double
    let turn: Turn
    let choose: (Turn) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Text("in \(Format.km(max(0, metres)))").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(Turn.allCases, id: \.self) { option in
                    GlassIconButton(symbol: Self.symbol(option), label: Self.label(option), isOn: option == turn) {
                        choose(option)
                    }
                }
            }
        }
        .padding(Theme.Spacing.md)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Next junction, \(name)")
    }

    static func symbol(_ turn: Turn) -> String {
        switch turn {
        case .left: "arrow.turn.up.left"
        case .straight: "arrow.up"
        case .right: "arrow.turn.up.right"
        }
    }

    static func label(_ turn: Turn) -> String {
        switch turn {
        case .left: "Turn left"
        case .straight: "Go straight on"
        case .right: "Turn right"
        }
    }
}

#Preview("Junction card") {
    JunctionCard(name: "Windmill Corner", metres: 820, turn: .left) { _ in }
        .padding()
        .background(Theme.background)
}
