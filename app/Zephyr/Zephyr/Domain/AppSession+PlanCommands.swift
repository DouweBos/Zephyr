// Domain/AppSession+PlanCommands.swift
// Zephyr
//
// `handle(_:)` for plan commands: each is an op the backend's planner applies; says what it changed and how to put it
// back.

import Foundation
import ZephyrKit

extension AppSession {
    @discardableResult
    func handle(_ command: PlanCommand) async -> PlanCommandOutcome {
        guard isSignedIn else {
            showsSignIn = true
            return .refused("Sign in to Zephyr first.")
        }
        let outcome = await run(command)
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

    // swiftlint:disable:next cyclomatic_complexity
    private func run(_ command: PlanCommand) async -> PlanCommandOutcome {
        let training = training
        let before = training.revision
        switch command {
        case .easeNextDays:
            guard let applied = await training.ask(.ease) else { return refusal() }
            let changes = training.lastChanges
            return done(changes.isEmpty ? "Eased the next days." : changes.joined(separator: " "), applied, before: before)
        case .rideIndoors(let id):
            guard let session = training.session(id: id) else { return missing(id) }
            guard let applied = await training.ask(.swap(sessionID: id, option: SwapOption.indoor.id, reason: "Asked to ride indoors"))
            else { return refusal() }
            return done("\(SessionReview.name(of: session)) goes indoors.", applied, before: before, link: .session(id: id))
        case .shuffle(let id):
            guard let session = training.session(id: id) else { return missing(id) }
            guard let applied = await training.ask(.anotherLikeThis(sessionID: session.id)),
                  let next = applied.workoutId.flatMap({ WorkoutLibrary.template(id: $0) })
            else { return refusal("Nothing similar fits that day.") }
            return done("Swapped \(SessionReview.name(of: session)) for \(next.name).", applied, before: before, link: .session(id: id))
        case .swapWorkout(let id, let templateID):
            guard let session = training.session(id: id) else { return missing(id) }
            guard let template = WorkoutLibrary.template(id: templateID) else { return .refused("There's no workout by that id.") }
            guard let applied = await training.swap(session, for: template) else { return refusal() }
            return done("\(template.name) replaces \(SessionReview.name(of: session)).", applied, before: before, link: .session(id: id),
                        warnings: applied.warnings)
        case .skip(let id, _):
            guard let session = training.session(id: id) else { return missing(id) }
            guard let applied = await training.skip(session) else { return refusal() }
            return done("Skipped \(SessionReview.name(of: session)).", applied, before: before, link: .session(id: id))
        case .move(let id, let day, _):
            guard let session = training.session(id: id) else { return missing(id) }
            guard let applied = await training.move(session, to: day) else { return refusal() }
            return done("Moved \(SessionReview.name(of: session)) to \(day.formatted(.dateTime.weekday(.wide))).", applied, before: before,
                        link: .session(id: id))
        case .schedule(let templateID, let day):
            guard let template = WorkoutLibrary.template(id: templateID) else { return .refused("There's no workout by that id.") }
            guard let applied = await training.schedule(template, on: day) else { return refusal() }
            return done("\(template.name) is on \(day.formatted(.dateTime.weekday(.wide).day().month())).", applied, before: before,
                        link: applied.sessionId.map { .session(id: $0) }, warnings: applied.warnings)
        case .undo(let revision):
            guard await training.undo(revision: revision) != nil else { return refusal() }
            return .done(summary: "Put the plan back.", link: nil, warnings: [], undo: nil)
        case .shapeTraining(let bias, let forThisBlock):
            let previous = training.profile.trainingBias
            let cleared = bias?.isNeutral ?? true
            guard let shaped = await training.applyBias(bias, forThisBlock: forThisBlock) else { return refusal() }
            shaping.load(training.profile)
            return .done(summary: cleared ? "Your plan is back to its focus." : "Reshaped your plan from today: \(shaped.days.count) days changed.",
                         link: .screen("plan"), warnings: shaped.notes, undo: .shapeTraining(previous, forThisBlock: nil))
        case .open(let link):
            open(link)
            return .done(summary: "Opened it.", link: link, warnings: [], undo: nil)
        }
    }

    /// The backend refused (its reason already shown) or couldn't be reached.
    private func refusal(_ reason: String? = nil) -> PlanCommandOutcome {
        .refused(reason ?? training.lastRefusal ?? "Zephyr didn't change the plan.")
    }

    /// Undo names the revision the change's own answer made, not the store's latest: another change (the launch's, a
    /// refresh's) may land while this one's follow-up loads, and undoing that would leave this one standing.
    private func done(_ summary: String, _ applied: PlanOpAnswer.Applied, before: Int, link: ZephyrLink? = nil,
                      warnings: [String] = []) -> PlanCommandOutcome {
        let made = applied.plan.revision
        return .done(summary: summary, link: link, warnings: warnings, undo: made > before ? .undo(revision: made) : nil)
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
