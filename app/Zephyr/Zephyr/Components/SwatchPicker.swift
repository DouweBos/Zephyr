// Components/SwatchPicker.swift
// Zephyr
//
// A row of colour swatches to pick one from, as the Garage paints a rider: each a button named for its colour; a
// swatch the rider's level hasn't unlocked shows a lock and can't be picked.

import SwiftUI

struct SwatchPicker<Value: Hashable>: View {
    let title: String
    let options: [Value]
    @Binding var selection: Value
    let color: (Value) -> Color
    let name: (Value) -> String
    /// The level that unlocks an option the rider doesn't have yet; nil when it's theirs.
    var lockedUntil: (Value) -> Int? = { _ in nil }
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
                    let locked = selected ? nil : lockedUntil(option)
                    Button { selection = option } label: {
                        Circle()
                            .fill(color(option))
                            .overlay(Circle().strokeBorder(Theme.border, lineWidth: 1))
                            .opacity(locked == nil ? 1 : 0.35)
                            .overlay {
                                if locked != nil {
                                    Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.textPrimary)
                                }
                            }
                            .frame(width: size, height: size)
                            .padding(3)
                            .overlay(Circle().strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2.5))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(locked != nil)
                    .help(locked.map { "Unlocks at level \($0)" } ?? name(option))
                    .accessibilityLabel("\(title): \(name(option))")
                    .accessibilityValue(locked.map { "Locked until level \($0)" } ?? "")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

#Preview("Swatch picker") {
    @Previewable @State var paint = 2
    let colors = Theme.World.kits
    SwatchPicker(title: "Jersey", options: Array(colors.indices), selection: $paint, color: { colors[$0] }, name: { "Paint \($0 + 1)" },
                 lockedUntil: { $0 > 7 ? $0 * 2 : nil })
        .padding()
        .frame(width: 320)
}
