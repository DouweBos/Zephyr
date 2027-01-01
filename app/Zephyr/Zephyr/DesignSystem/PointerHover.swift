// DesignSystem/PointerHover.swift
// Zephyr
//
// Hover under an iPad's pointer or trackpad; the Mac's controls show hover their own way.

import SwiftUI

enum PointerHoverStyle {
    /// Tappable cards and tiles rise.
    case lift
    /// Buttons take a highlight.
    case highlight
}

extension View {
    @ViewBuilder func pointerHover(_ style: PointerHoverStyle = .lift) -> some View {
        #if os(iOS)
        switch style {
        case .lift: hoverEffect(.lift)
        case .highlight: hoverEffect(.highlight)
        }
        #else
        self
        #endif
    }
}

#Preview("Pointer hover") {
    VStack(spacing: Theme.Spacing.lg) {
        Text("A card that lifts").card().pointerHover()
        GlassIconButton(symbol: "pause.fill", label: "Pause") {}
    }
    .padding()
    .background(Theme.background)
}
