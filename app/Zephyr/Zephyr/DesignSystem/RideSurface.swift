// DesignSystem/RideSurface.swift
// Zephyr
//
// The ride's cards: light frosted HUD panels while they float over the world, plain cards on the background in the flat
// ride view.

import SwiftUI

extension EnvironmentValues {
    /// Whether ride cards float over a world (frosted panels) or sit on the background (cards).
    @Entry var floatsOverWorld = true
}

private struct RideSurface<S: Shape>: ViewModifier {
    @Environment(\.floatsOverWorld) private var floats
    let shape: S

    func body(content: Content) -> some View {
        if floats {
            content.hudPanel(in: shape)
        } else {
            content
                .background(Theme.surface, in: shape)
                .overlay(shape.stroke(Theme.border, lineWidth: 0.5))
        }
    }
}

extension View {
    func rideSurface(in shape: some Shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)) -> some View {
        modifier(RideSurface(shape: shape))
    }
}

#Preview("Ride surface") {
    VStack(spacing: Theme.Spacing.md) {
        Text("Over the world").padding().rideSurface()
        Text("On the background").padding().rideSurface().environment(\.floatsOverWorld, false)
    }
    .padding()
    .background(Theme.background)
}
