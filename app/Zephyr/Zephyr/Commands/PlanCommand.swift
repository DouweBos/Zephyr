// Commands/PlanCommand.swift
// Zephyr
//
// Changes to the plan and navigation that carry an argument (a session, a day, a workout), dispatched through
// `AppSession.handle(_:)` like `ZephyrAction`. The assistant's tools use nothing else, so the planner stays the only
// thing that changes the plan.

import Foundation
import ZephyrKit

enum PlanCommand: Hashable {
    /// Ease the next days, as Training › Ease the Next Days does.
    case easeNextDays
    /// The same session on the trainer.
    case rideIndoors(sessionID: String)
    /// Another workout like it that fits the day.
    case shuffle(sessionID: String)
    /// A library workout or one of the rider's own in the session's place.
    case swapWorkout(sessionID: String, templateID: String)
    case skip(sessionID: String, reason: String)
    case move(sessionID: String, to: Date, reason: String)
    /// A workout on a day this week: in place of its ride, or added.
    case schedule(templateID: String, on: Date)
    /// "Shape your training"'s nudges, re-planning from today; nil clears them. `forThisBlock` as the shape op takes it.
    case shapeTraining(TrainingBias?, forThisBlock: Bool?)
    /// Puts back what the change that made the plan's `revision` touched, to undo one of the above.
    case undo(revision: Int)
    case open(ZephyrLink)
}

/// What a command did, with the command that undoes it.
enum PlanCommandOutcome: Equatable {
    case done(summary: String, link: ZephyrLink?, warnings: [String], undo: PlanCommand?)
    case refused(String)
}
