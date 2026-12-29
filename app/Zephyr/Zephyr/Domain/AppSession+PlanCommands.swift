// Domain/AppSession+PlanCommands.swift
// Zephyr
//
// `handle(_:)` for plan commands: each goes through the planner (TrainingStore and ZephyrKit's PlanEdits) and says what
// it changed and how to put it back.

import Foundation
import ZephyrKit

extension AppSession {
    @discardableResult
    func handle(_ command: PlanCommand) async -> PlanCommandOutcome {
        guard isSignedIn else {
            showsSignIn = true
            return .refused("Sign in to Zephyr first.")
        }
        let outcome = run(command)
        if case .done(let summary, _, _, _) = outcome, command.changesPlan { show(summary) }
        return outcome
    }

    /// Plan's drag and Move to: the planner's own move, its refusal shown with the reason.
    func moveSession(_ id: String, to day: Date) async {
        if case .refused(let reason) = await handle(.move(sessionID: id, to: day, reason: "Moved by you")) { show(reason) }
    }

    /// One outdoor ride to the Garmin from its detail, the result shown as a toast.
    func sendToGarmin(_ session: PlannedSession) async {
        await connections.send(session, to: .garmin)
        if let message = connections.message {
            show(message)
            connections.dismissMessage()
        }
    }

    /// Whether the session's detail offers Send to Garmin: a planned outdoor ride and a Garmin connected.
    func canSendToGarmin(_ session: PlannedSession) -> Bool {
        session.isOutdoorRide && session.status == .planned && connections.workoutDestinations.contains { $0.providerID == .garmin }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func run(_ command: PlanCommand) -> PlanCommandOutcome {
        let training = training
        switch command {
        case .easeNextDays:
            let before = training.plan.weeks
            training.replanTired()
            let changes = training.lastChanges.map(\.message)
            return done(changes.isEmpty ? "Eased the next days." : changes.joined(separator: " "), before: before)
        case .rideIndoors(let id):
            guard let session = training.session(id: id) else { return missing(id) }
            guard session.isOutdoorRide, session.status == .planned, training.profile.hasSmartTrainer else {
                return .refused("Only a planned outdoor ride can go indoors, and only with a smart trainer.")
            }
            let before = training.plan.weeks
            training.swap(.indoor, session: session, reason: "Asked to ride indoors")
            return done("\(Replanner.name(of: session)) goes indoors.", before: before, link: .session(id: id))
        case .shuffle(let id):
            guard let session = training.session(id: id) else { return missing(id) }
            let before = training.plan.weeks
            guard let next = training.shuffle(session) else { return .refused("Nothing similar fits that day.") }
            return done("Swapped \(Replanner.name(of: session)) for \(next.name).", before: before, link: .session(id: id))
        case .swapWorkout(let id, let templateID):
            guard let session = training.session(id: id) else { return missing(id) }
            guard let template = WorkoutLibrary.template(id: templateID) else { return .refused(PlanEditError.unknownWorkout.localizedDescription) }
            guard session.status == .planned else { return .refused(PlanEditError.notPlanned(Replanner.name(of: session)).localizedDescription) }
            let warnings = training.swapPreview(template, for: session)?.warnings.map(\.message) ?? []
            let before = training.plan.weeks
            training.swap(session, for: template)
            return done("\(template.name) replaces \(Replanner.name(of: session)).", before: before, link: .session(id: id), warnings: warnings)
        case .skip(let id, let reason):
            return edit(id) { week in try PlanEdits.skip(id, in: week, reason: reason) } summary: { "Skipped \($0)." }
        case .move(let id, let day, let reason):
            let profile = training.profile
            let today = training.now()
            return edit(id) { week in
                try PlanEdits.move(id, to: day, in: week, profile: profile, today: today, reason: reason)
            } summary: { "Moved \($0) to \(day.formatted(.dateTime.weekday(.wide)))." }
        case .schedule(let templateID, let day):
            guard let template = WorkoutLibrary.template(id: templateID) else { return .refused(PlanEditError.unknownWorkout.localizedDescription) }
            guard let week = training.plan.week(containing: day) else { return .refused(PlanEditError.notThisWeek.localizedDescription) }
            do {
                let before = training.plan.weeks
                let result = try PlanEdits.schedule(template, on: day, in: week, profile: training.profile, today: training.now())
                training.update(result.week)
                return done("\(template.name) is on \(day.formatted(.dateTime.weekday(.wide).day().month())).", before: before,
                            link: .session(id: result.sessionID), warnings: result.warnings.map(\.message))
            } catch {
                return .refused(error.localizedDescription)
            }
        case .restore(let weeks):
            weeks.forEach(training.update)
            return .done(summary: "Put the plan back.", link: nil, warnings: [], undo: nil)
        case .shapeTraining(let bias):
            let previous = training.profile.trainingBias
            let cleared = bias?.isNeutral ?? true
            let days = training.applyBias(bias)
            shaping.load(training.profile)
            return .done(summary: cleared ? "Your plan is back to its focus." : "Reshaped your plan from today: \(days.count) days changed.",
                         link: .screen("plan"), warnings: training.nudgeNotes, undo: .shapeTraining(previous))
        case .open(let link):
            open(link)
            return .done(summary: "Opened it.", link: link, warnings: [], undo: nil)
        }
    }

    /// Weeks are small, so undo puts back every week the change could have touched.
    private func done(_ summary: String, before: [TrainingWeek], link: ZephyrLink? = nil, warnings: [String] = []) -> PlanCommandOutcome {
        let changed = before.filter { old in training.plan.weeks.first { $0.id == old.id } != old }
        return .done(summary: summary, link: link, warnings: warnings, undo: changed.isEmpty ? nil : .restore(changed))
    }

    private func edit(_ id: String, _ change: (TrainingWeek) throws -> TrainingWeek, summary: (String) -> String) -> PlanCommandOutcome {
        guard let session = training.session(id: id), let week = training.week(containing: session) else { return missing(id) }
        do {
            let before = training.plan.weeks
            training.update(try change(week))
            return done(summary(Replanner.name(of: session)), before: before, link: .session(id: id))
        } catch {
            return .refused(error.localizedDescription)
        }
    }

    private func missing(_ id: String) -> PlanCommandOutcome { .refused("There's no session \(id) in the plan; get_plan lists them.") }

    /// Sessions open in Plan (or Today, when it's today's); workouts, rides and routes in a sheet over the screen.
    func open(_ link: ZephyrLink) {
        switch link {
        case .session(let id):
            guard let session = training.session(id: id) else { return }
            if !(selectedTab == .today && Calendar.training.isDate(session.date, inSameDayAs: training.now())) { select(.plan) }
            openSession(id)
        case .screen(let name):
            if let tab = AppTab(rawValue: name), AppTab.tabs(signedIn: isSignedIn).contains(tab) { select(tab) }
        case .workout, .activity, .route:
            openedLink = link
        }
    }
}

private extension PlanCommand {
    var changesPlan: Bool {
        switch self {
        case .open: false
        default: true
        }
    }
}
