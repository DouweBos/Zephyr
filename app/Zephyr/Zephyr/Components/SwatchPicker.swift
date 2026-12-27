// Components/SwatchPicker.swift
// Zephyr
//
// A row of colour swatches to pick one from, as the Garage paints a rider: each a button named for its colour.

import SwiftUI

struct SwatchPicker<Value: Hashable>: View {
    let title: String
    let options: [Value]
    @Binding var selection: Value
    let color: (Value) -> Color
    let name: (Value) -> String
    @ScaledMetric private var size: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(name(selection)).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size + 8), spacing: Theme.Spacing.xs)], alignment: .leading,
                      spacing: Theme.Spacing.xs) {
                ForEach(options, id: \.self) { option in
                    let selected = option == selection
                    Button { selection = option } label: {
                        Circle()
                            .fill(color(option))
                            .overlay(Circle().strokeBorder(Theme.border, lineWidth: 1))
                            .frame(width: size, height: size)
                            .padding(3)
                            .overlay(Circle().strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2.5))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title): \(name(option))")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

#Preview("Swatch picker") {
    @Previewable @State var paint = 2
    let colors = Theme.World.kits
    SwatchPicker(title: "Jersey", options: Array(colors.indices), selection: $paint, color: { colors[$0] }, name: { "Paint \($0 + 1)" })
        .padding()
        .frame(width: 320)
}
