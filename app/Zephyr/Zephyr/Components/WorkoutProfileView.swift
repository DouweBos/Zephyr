// Components/WorkoutProfileView.swift
// Zephyr
//
// A workout's shape: one bar per step, height by intensity, colored by zone. Optional playhead for live rides.

import SwiftUI
import ZephyrKit

struct WorkoutProfileView: View {
    let steps: [WorkoutStep]
    /// Seconds into the workout, for the live ride view.
    var position: Int?
    var height: CGFloat = 64

    private var total: Int { max(1, steps.reduce(0) { $0 + $1.durationSec }) }
    private var ceiling: Double { max(1.2, (steps.map(\.powerHigh).max() ?? 1) * 1.05) }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: 1) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                        StepShape(low: step.powerLow / ceiling, high: step.powerHigh / ceiling)
                            .fill((step.freeRide ? Theme.textSecondary.opacity(0.4) : Theme.zone(step.target)).opacity(isPast(step) ? 0.45 : 1))
                            .frame(width: max(1, width * Double(step.durationSec) / Double(total) - 1))
                    }
                }
                if let position {
                    Rectangle()
                        .fill(Theme.textPrimary)
                        .frame(width: 2)
                        .offset(x: width * Double(min(position, total)) / Double(total))
                }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private func isPast(_ step: WorkoutStep) -> Bool {
        guard let position else { return false }
        var start = 0
        for candidate in steps {
            if candidate == step { break }
            start += candidate.durationSec
        }
        return start + step.durationSec <= position
    }

    private var accessibilityText: String {
        let peak = Int(((steps.map(\.powerHigh).max() ?? 0) * 100).rounded())
        return "Workout profile, \(steps.count) steps, peaking at \(peak)% of FTP"
    }
}

/// A bar whose top slopes from `low` to `high`, so warm-ups and cool-downs read as ramps.
private struct StepShape: Shape {
    let low: Double
    let high: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - rect.height * low))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - rect.height * high))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview("Workout profile") {
    VStack(spacing: 24) {
        WorkoutProfileView(steps: WorkoutLibrary.template(id: "end-90")!.steps)
        WorkoutProfileView(steps: WorkoutLibrary.templates(in: .vo2max)[0].steps)
        WorkoutProfileView(steps: WorkoutLibrary.templates(in: .sweetSpot)[2].steps, position: 1_500)
    }
    .padding()
    .background(Theme.background)
}
