// Components/RestTimerBar.swift
// Zephyr
//
// The rest between strength sets, in place of the set: what's left on a ring running down, what's next, +15 s and Skip.

import SwiftUI
import ZephyrKit

struct RestTimerBar: View {
    let rest: StrengthRest
    var next: String?
    let onExtend: () -> Void
    let onSkip: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = rest.remaining(at: context.date)
            VStack(spacing: Theme.Spacing.lg) {
                ZStack {
                    Circle().stroke(Theme.subtleFill, lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: Double(left) / Double(max(rest.seconds, 1)))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("Rest").font(.caption).foregroundStyle(Theme.textSecondary)
                        Text(Format.clock(left)).font(.metricLarge).foregroundStyle(Theme.textPrimary)
                    }
                }
                .frame(width: 140, height: 140)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Rest, \(left) seconds left")
                if let next {
                    Text(next).font(.subheadline).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
                }
                HStack {
                    Button("+15 s", action: onExtend)
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Rest 15 seconds longer")
                    Button("Skip", action: onSkip)
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("Skip the rest")
                }
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity)
            .card()
        }
    }
}

#Preview("Rest timer") {
    let template = StrengthLibrary.sessions[0]
    let logs = template.exercises.map { p in
        ExerciseLog(exerciseID: p.exerciseID, sets: (0..<p.sets).map { SetLog(reps: p.reps, weightKg: 20, completed: $0 == 0) })
    }
    VStack {
        if let rest = StrengthRest.after(completing: logs[0].sets[0].id, in: logs, template: template, at: .now) {
            RestTimerBar(rest: rest, next: "Next: Back Squat, set 2 of 4", onExtend: {}, onSkip: {}).padding()
        }
    }
    .frame(height: 340)
    .background(Theme.background)
}
