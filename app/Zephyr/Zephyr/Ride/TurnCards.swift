// Ride/TurnCards.swift
// Zephyr
//
// Riding free near a fork: one card for each way on, its arrow, name, where it leads and a sketch of the road, the way
// the rider will go lit in the accent. Clickable or tappable until the way is laid, then the rest dim to the junction.

import SwiftUI
import ZephyrKit

struct TurnCards: View {
    let choice: TurnChoice
    let choose: (Turn) -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Text("\(choice.junction) in \(Format.km(max(0, choice.toJunctionM)))")
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
                .rideSurface(in: Capsule())
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                ForEach(Array(choice.branches.enumerated()), id: \.offset) { index, branch in
                    card(branch, isChosen: index == choice.chosen)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Turns at \(choice.junction)")
    }

    private func card(_ branch: TurnChoice.Branch, isChosen: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        // Not .disabled once laid: that would dim the chosen card too.
        return Button { if !choice.locked { choose(branch.turn) } } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                TurnSketch(shape: branch.shape, isChosen: isChosen)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                HStack(spacing: Theme.Spacing.xs) {
                    Image(systemName: branch.symbol)
                        .font(.cardTitle)
                        .foregroundStyle(isChosen ? Theme.accent : Theme.textPrimary)
                    Text(branch.title).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(2)
                }
                if let subtitle = branch.subtitle {
                    Label {
                        Text(subtitle).lineLimit(1)
                    } icon: {
                        if let segment = branch.segment { Image(systemName: segment.kind.symbol) }
                    }
                    .labelStyle(.titleAndIcon)
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(Theme.Spacing.md)
            .frame(minWidth: 96, maxWidth: 168, maxHeight: .infinity, alignment: .topLeading)
            .background(isChosen ? Theme.selectionFill : .clear, in: shape)
            .rideSurface(in: shape)
            .overlay(shape.stroke(isChosen ? Theme.accent : .clear, lineWidth: 2))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!choice.locked)
        .opacity(choice.locked && !isChosen ? 0.45 : 1)
        .accessibilityLabel(Self.accessibilityLabel(branch))
        .accessibilityValue(isChosen ? (choice.locked ? "Taking this way" : "Chosen") : "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityHint(choice.locked ? "" : "Takes this way at \(choice.junction)")
    }

    static func accessibilityLabel(_ branch: TurnChoice.Branch) -> String {
        let way = switch branch.symbol {
        case "arrow.up": "straight on"
        case "arrow.uturn.down": "turn around"
        case "arrow.up.left": "bear left"
        case "arrow.up.right": "bear right"
        default: branch.angle > 0 ? "turn left" : "turn right"
        }
        return [branch.title, branch.subtitle, way].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The road arriving from below to the junction at the centre, and the way on's first stretch from there.
private struct TurnSketch: View {
    let shape: [[Double]]
    let isChosen: Bool

    var body: some View {
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height * 0.62)
            let reach = shape.reduce(60.0) { max($0, abs($1.first ?? 0), abs($1.last ?? 0)) }
            let scale = Double(min(size.width / 2, size.height * 0.6) - 4) / reach
            var arriving = Path()
            arriving.move(to: CGPoint(x: centre.x, y: size.height))
            arriving.addLine(to: centre)
            context.stroke(arriving, with: .color(Theme.textSecondary.opacity(0.5)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            var way = Path()
            way.move(to: centre)
            for p in shape where p.count == 2 {
                way.addLine(to: CGPoint(x: centre.x + p[0] * scale, y: centre.y - p[1] * scale))
            }
            context.stroke(way, with: .color(isChosen ? Theme.accent : Theme.textPrimary.opacity(0.7)),
                           style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: centre.x - 3, y: centre.y - 3, width: 6, height: 6)), with: .color(Theme.textPrimary))
        }
        .accessibilityHidden(true)
    }
}

extension TurnChoice {
    /// A fork as the previews and snapshots draw it.
    static let preview = TurnChoice(junction: "Polder Cross", toJunctionM: 420, chosen: 2, branches: [
        .init(turn: .left, angle: 1.4, road: "Polder Lane", towards: "Windmill Corner",
              shape: (0...12).map { [-Double($0 * $0) * 1.3, Double($0) * 9] }),
        .init(turn: .straight, angle: 0.1, road: "Dyke Road", towards: "Sluice Gate", shape: (0...12).map { [Double($0) * 2, Double($0) * 20] }),
        .init(turn: .right, angle: -1.2, road: "Sluice Road", segment: .init(name: "Sluice Sprint", kind: .sprint),
              shape: (0...12).map { [Double($0) * 18, Double($0) * 3] })
    ])
}

#Preview("Turn cards") {
    TurnCards(choice: .preview) { _ in }
        .padding(40)
        .background(Theme.World.sky)
}

#Preview("Turn cards, laid") {
    var choice = TurnChoice.preview
    choice.locked = true
    choice.toJunctionM = 120
    return TurnCards(choice: choice) { _ in }
        .padding(40)
        .background(Theme.World.sky)
}
