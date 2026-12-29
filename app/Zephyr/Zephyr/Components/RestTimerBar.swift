// Components/RestTimerBar.swift
// Zephyr
//
// The rest between strength sets, floating over the session: what's left, a ring running down, +15 s and Skip.

import SwiftUI
import ZephyrKit

struct RestTimerBar: View {
    let rest: StrengthRest
    let onExtend: () -> Void
    let onSkip: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = rest.remaining(at: context.date)
            HStack(spacing: Theme.Spacing.md) {
                ZStack {
                    Circle().stroke(Theme.subtleFill, lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: Double(left) / Double(max(rest.seconds, 1)))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Rest").font(.caption).foregroundStyle(Theme.textSecondary)
                    Text(Format.clock(left)).font(.metricSmall).foregroundStyle(Theme.textPrimary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Rest, \(left) seconds left")
                Spacer()
                Button("+15 s", action: onExtend)
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Rest 15 seconds longer")
                Button("Skip", action: onSkip)
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Skip the rest")
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
            .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        }
    }
}

#Preview("Rest timer") {
    let template = StrengthLibrary.sessions[0]
    let logs = template.exercises.map { p in
        ExerciseLog(exerciseID: p.exerciseID, sets: (0..<p.sets).map { SetLog(reps: p.reps, weightKg: 20, completed: $0 == 0) })
    }
    VStack {
        Spacer()
        if let rest = StrengthRest.after(completing: logs[0].sets[0].id, in: logs, template: template, at: .now) {
            RestTimerBar(rest: rest, onExtend: {}, onSkip: {}).padding()
        }
    }
    .frame(height: 300)
    .background(Theme.background)
}
