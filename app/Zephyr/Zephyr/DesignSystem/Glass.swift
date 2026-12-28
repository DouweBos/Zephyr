// DesignSystem/Glass.swift
// Zephyr
//
// Liquid Glass where the OS has it (iOS and macOS 26), a material that reads the same way before that.
// Used sparingly: only for chrome that floats over content (the ride controls, the tab accessory).

import SwiftUI

extension View {
    /// A glass surface in `shape`; `tint` colors it, `interactive` makes it react to touch like a control.
    func glass(in shape: some Shape = Capsule(), tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: shape, tint: tint, interactive: interactive))
    }

    /// A glass card: the floating counterpart of `.card()`.
    func glassCard(padding: CGFloat = Theme.Spacing.lg, cornerRadius: CGFloat = Theme.Radius.glass) -> some View {
        self.padding(padding).glass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Glass button chrome; `prominent` fills it with the accent for the primary action.
    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26, macOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }
}

extension EnvironmentValues {
    /// Draws glass as the pre-26 material: a hosting view's cached snapshot comes out blank with Liquid Glass in it.
    @Entry var glassAsMaterial = false
}

private struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.glassAsMaterial) private var asMaterial

    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *), !asMaterial {
            content.glassEffect(style, in: shape)
        } else {
            content.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(0.35)) }
                    shape.stroke(Theme.textPrimary.opacity(0.12), lineWidth: 0.5)
                }
            }
        }
    }

    @available(iOS 26, macOS 26, *)
    private var style: Glass {
        var style = Glass.regular
        if let tint { style = style.tint(tint) }
        if interactive { style = style.interactive() }
        return style
    }
}

/// Lets neighbouring glass shapes blend and morph into each other, as the system's own controls do.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = Theme.Spacing.sm
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

#Preview {
    VStack(spacing: Theme.Spacing.lg) {
        GlassGroup {
            HStack {
                Label("ERG", systemImage: "bolt.fill").padding(.horizontal).padding(.vertical, 10).glass()
                Image(systemName: "pause.fill").padding(12).glass(in: Circle(), interactive: true)
            }
        }
        Text("A glass card").glassCard()
        Button("Start Ride") {}.glassButtonStyle(prominent: true)
    }
    .padding(40)
    .background(Theme.background)
}
