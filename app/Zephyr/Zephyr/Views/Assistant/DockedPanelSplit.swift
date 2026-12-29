// Views/Assistant/DockedPanelSplit.swift
// Zephyr
//
// The screen with a panel docked on its right behind a draggable hairline, as Atrium's: the panel keeps the width it's
// given and gives way when the window shrinks.

#if os(macOS)
import AppKit
import SwiftUI

struct DockedPanelSplit<Centre: View, Panel: View>: View {
    static var minWidth: CGFloat { 320 }
    static var maxWidth: CGFloat { 720 }
    /// What the screen keeps beside the panel.
    static var centreMinWidth: CGFloat { 460 }

    let showsPanel: Bool
    /// The panel's width; written once a drag ends, so nothing redraws every frame.
    @Binding var width: Double
    @ViewBuilder let centre: () -> Centre
    @ViewBuilder let panel: () -> Panel

    @State private var total: CGFloat = 0
    @GestureState private var dragged: CGFloat?

    /// `wanted` held between the bounds, squeezed so the screen keeps its minimum.
    nonisolated static func extent(_ wanted: CGFloat, total: CGFloat) -> CGFloat {
        let held = min(max(wanted, minWidth), maxWidth)
        guard total > 0 else { return held }
        let room = total - centreMinWidth - PanelSplitHandle.thickness
        return max(min(held, room), min(minWidth, max(room, 0)))
    }

    private var held: CGFloat { Self.extent(CGFloat(width), total: total) }

    var body: some View {
        HStack(spacing: 0) {
            centre().frame(maxWidth: .infinity)
            if showsPanel {
                PanelSplitHandle()
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .updating($dragged) { value, state, _ in state = Self.extent(held - value.translation.width, total: total) }
                        .onEnded { value in
                            let final = Self.extent(held - value.translation.width, total: total)
                            if final != held { width = Double(final) }
                        })
                panel().frame(width: dragged ?? held)
                    .transition(.move(edge: .trailing))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { total = $0 }
    }
}

/// The hairline between the screen and the panel, with the resize cursor.
struct PanelSplitHandle: View {
    nonisolated static let thickness: CGFloat = 7

    var body: some View {
        Rectangle().fill(Theme.border)
            .frame(width: 1)
            .padding(.horizontal, (Self.thickness - 1) / 2)
            .contentShape(Rectangle())
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .accessibilityLabel("Resize the assistant")
    }
}

#Preview("Docked panel split") {
    @Previewable @State var width = 360.0
    DockedPanelSplit(showsPanel: true, width: $width) {
        Text("Screen").frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
    } panel: {
        Text("Panel").frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.surface)
    }
    .frame(width: 900, height: 500)
}
#endif
