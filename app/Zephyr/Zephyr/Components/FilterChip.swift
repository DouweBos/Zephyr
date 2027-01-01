// Components/FilterChip.swift
// Zephyr
//
// A capsule that filters a list, filled with the accent when chosen; a row of them scrolls sideways.

import SwiftUI

struct FilterChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? Theme.onAccent : Theme.textPrimary)
                .background(selected ? Theme.accent : Theme.subtleFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One choice among `options`, as a sideways-scrolling row of chips.
struct ChipRow<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var label: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(options, id: \.value) { option in
                    FilterChip(title: option.title, selected: selection == option.value) { selection = option.value }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

#Preview("Filter chips") {
    @Previewable @State var choice = 1
    ChipRow(options: [(1, "All"), (2, "Whole body"), (3, "Upper body")], selection: $choice, label: "Focus")
        .padding()
        .background(Theme.background)
}
