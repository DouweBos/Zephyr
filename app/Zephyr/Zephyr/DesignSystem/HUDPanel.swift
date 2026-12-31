// DesignSystem/HUDPanel.swift
// Zephyr
//
// The ride HUD's light frosted panel over the world: a bright material with dark, crisp type, the same by day and
// night. A material rather than Liquid Glass, which picked up the world's greens and browns and read olive.

import SwiftUI

private struct HUDPanel<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.regularMaterial)
                    shape.fill(Theme.surface.opacity(0.5))
                }
            }
            .overlay(shape.stroke(Theme.surface.opacity(0.9), lineWidth: 1))
            .shadow(color: Theme.World.cover.opacity(0.2), radius: 16, y: 6)
            .environment(\.colorScheme, .light)
    }
}

extension View {
    /// A light frosted HUD panel in `shape`; everything inside reads in the light palette.
    func hudPanel(in shape: some Shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)) -> some View {
        modifier(HUDPanel(shape: shape))
    }
}

#Preview("HUD panel") {
    VStack(spacing: Theme.Spacing.md) {
        Text("Light frost over the world").font(.rowTitle).foregroundStyle(Theme.textPrimary).padding().hudPanel()
        Text("243 W").font(.metricHero).foregroundStyle(Theme.textPrimary).padding().hudPanel(in: Capsule())
    }
    .padding(40)
    .background(Theme.World.sky)
}
