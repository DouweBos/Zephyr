// Ride/Events/EventCalendar.swift
// Zephyr
//
// Zephyr Ride's calendar as its server answered it (`GET /api/events`, cached with the rider's plan): the day's events
// on Aeolia's routes, what each costs the rider, how it sits with today's plan, what to offer first and sign-ups.

import Foundation
import ZephyrKit

/// What an event is expected to cost the rider: how long, how hard (intensity factor) and the training load.
typealias EventLoad = EventsAnswer.Load

/// How an event sits with the day's plan: a group workout of the planned session, a stand-in for it, or an extra ride
/// the replan will answer, with what it will do.
struct EventFit: Hashable {
    enum Verdict: Hashable {
        case ridesSession(PlannedSession)
        case standsIn(PlannedSession)
        case offPlan
    }

    typealias Warning = EventsAnswer.Fit.Warning

    let event: RideEvent
    let load: EventLoad?
    let verdict: Verdict
    let warnings: [Warning]

    /// The planned session the ride will complete, when it fits the plan.
    var session: PlannedSession? {
        switch verdict {
        case .ridesSession(let session), .standsIn(let session): session
        case .offPlan: nil
        }
    }

    static func offPlan(_ event: RideEvent) -> EventFit { EventFit(event: event, load: nil, verdict: .offPlan, warnings: []) }
}

enum EventCalendar {
    struct Day {
        let events: [RideEvent]
        let fits: [String: EventFit]
        let offers: [EventFit]
        /// The rider's race category.
        let category: RaceCategory?
        let signedUp: Set<String>

        static let empty = Day(events: [], fits: [:], offers: [], category: nil, signedUp: [])

        func fit(_ event: RideEvent) -> EventFit { fits[event.id] ?? .offPlan(event) }

        func isSignedUp(_ event: RideEvent) -> Bool { signedUp.contains(event.id) }

        /// The events still to come or taking riders at `now`.
        func upcoming(at now: Date) -> [RideEvent] { events.filter { $0.availability(at: now) != .closed || $0.start > now } }
    }

    /// A day as the server answered it, its verdicts' sessions found in the plan (`session(id:)`).
    static func day(_ answer: EventsAnswer?, session: (String) -> PlannedSession?) -> Day {
        guard let answer else { return .empty }
        let byID = Dictionary(answer.events.map { ($0.id, $0) }) { first, _ in first }
        var fits: [String: EventFit] = [:]
        for fit in answer.fits ?? [] {
            guard let event = byID[fit.eventID] else { continue }
            let planned = fit.verdict.sessionID.flatMap(session)
            let verdict: EventFit.Verdict = switch (fit.verdict.kind, planned) {
            case ("ridesSession", .some(let s)): .ridesSession(s)
            case ("standsIn", .some(let s)): .standsIn(s)
            default: .offPlan
            }
            fits[fit.eventID] = EventFit(event: event, load: fit.load, verdict: verdict, warnings: fit.warnings)
        }
        return Day(events: answer.events, fits: fits, offers: (answer.offers ?? []).compactMap { fits[$0] }, category: answer.category,
                   signedUp: Set(answer.signedUp ?? []))
    }
}
