// Components/ChoiceCards.swift
// Zephyr
//
// A grid of small named cards to pick one from, as the Garage's hair styles: the chosen card ringed in the accent.

import SwiftUI

struct ChoiceCards<Value: Hashable>: View {
    let title: String
    let options: [Value]
    @Binding var selection: Value
    let name: (Value) -> String
    @ScaledMetric private var minWidth: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: Theme.Spacing.xs)], alignment: .leading,
                      spacing: Theme.Spacing.xs) {
                ForEach(options, id: \.self) { option in
                    let selected = option == selection
                    Button { selection = option } label: {
                        Text(name(option))
                            .font(.caption)
                            .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .padding(.horizontal, Theme.Spacing.xs)
                            .background(selected ? Theme.selectionFill : Theme.subtleFill,
                                        in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile)
                                .strokeBorder(selected ? Theme.accent : Theme.border, lineWidth: selected ? 2 : 1))
                            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title): \(name(option))")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

#Preview("Choice cards") {
    @Previewable @State var style = 1
    ChoiceCards(title: "Hair style", options: Array(0..<5), selection: $style, name: { ["Crew cut", "Swept crop", "Tousled crop", "Bob", "Ponytail"][$0] })
        .padding()
        .frame(width: 340)
}
