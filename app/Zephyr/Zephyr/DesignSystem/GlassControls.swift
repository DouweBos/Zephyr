// DesignSystem/GlassControls.swift
// Zephyr
//
// Floating controls: round glass buttons and toasts, for chrome over content.

import SwiftUI

/// The chrome of a round glass button; `GlassIconButton` and menus that look like one use it.
struct GlassIcon: View {
    let symbol: String
    var tint: Color?
    var isOn = false
    var size: CGFloat = 44
    var color: Color?

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.39, weight: .semibold))
            .foregroundStyle(color ?? (isOn ? Theme.accent : Theme.textPrimary))
            .frame(width: size, height: size)
            .contentShape(Circle())
            .glass(in: Circle(), tint: tint, interactive: true)
    }
}

struct GlassIconButton: View {
    let symbol: String
    let label: String
    var tint: Color?
    var isOn = false
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) { GlassIcon(symbol: symbol, tint: tint, isOn: isOn, size: size) }
            .buttonStyle(.plain)
            .pointerHover(.highlight)
            .accessibilityLabel(label)
    }
}

/// A short message floating over the content; it doesn't move anything out of the way.
struct GlassToast: View {
    let symbol: String
    let message: String
    var tone: Banner.Tone?
    var onDismiss: (() -> Void)?
    /// One quiet action beside the message.
    var action: Action?
    /// The ride HUD's light frost instead of glass, over the world.
    var frosted = false

    struct Action {
        let symbol: String
        let label: String
        let perform: () -> Void
    }

    private var color: Color {
        switch tone {
        case .caution: Theme.warning
        case .negative: Theme.danger
        case .positive: Theme.success
        case nil: Theme.accent
        }
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(color)
            Text(message)
                .font(.callout)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action: action.perform) {
                    Image(systemName: action.symbol).font(.callout.weight(.semibold)).foregroundStyle(color).padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(action.label)
            }
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.textSecondary).padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.leading, Theme.Spacing.lg)
        .padding(.trailing, Theme.Spacing.sm)
        .padding(.vertical, Theme.Spacing.md)
        .frame(maxWidth: 560)
        .modifier(ToastSurface(frosted: frosted))
    }

    private struct ToastSurface: ViewModifier {
        let frosted: Bool

        func body(content: Content) -> some View {
            if frosted {
                content.hudPanel(in: RoundedRectangle(cornerRadius: Theme.Radius.pill, style: .continuous))
            } else {
                content.glass(in: RoundedRectangle(cornerRadius: Theme.Radius.pill, style: .continuous))
            }
        }
    }
}

#Preview {
    VStack(spacing: Theme.Spacing.lg) {
        GlassGroup {
            HStack {
                GlassIconButton(symbol: "forward.end.fill", label: "Skip interval") {}
                GlassIconButton(symbol: "bolt.fill", label: "ERG", isOn: true) {}
                GlassIconButton(symbol: "xmark", label: "End ride", tint: Theme.danger) {}
            }
        }
        GlassToast(symbol: "checkmark.circle.fill", message: "Ride saved.", tone: .positive, onDismiss: {})
        GlassToast(symbol: "exclamationmark.triangle.fill", message: "Trainer disconnected.", tone: .negative)
    }
    .padding()
    .background(Theme.background)
}
