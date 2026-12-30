// Ride/Events/AppSession+Events.swift
// Zephyr
//
// Zephyr Ride's events: today's calendar with the planned session's group workouts in it, how each fits the plan, and
// joining one, into its pen or straight into the field.

import Foundation
import RideEngineC
import ZephyrKit

extension AppSession {
    /// A day of the server's calendar as last answered (today's and tomorrow's are kept), each event's fit to the plan.
    func eventDay(on date: Date) -> EventCalendar.Day {
        EventCalendar.day(training.eventDays[ISO8601.day(date)]) { [training] in training.session(id: $0) }
    }

    /// Today's calendar, each event's fit to today's plan (none signed out), the offers and sign-ups.
    var eventDay: EventCalendar.Day { eventDay(on: training.now()) }

    /// Whether the server's calendar for today has come in at least once.
    var hasEventCalendar: Bool { training.eventDays[ISO8601.day(training.now())] != nil }

    /// Today's calendar, start to end.
    var eventsToday: [RideEvent] { eventDay.events }

    /// How `event` sits with today's plan; an event off today's calendar is an extra ride.
    func eventFit(_ event: RideEvent) -> EventFit { eventDay.fit(event) }

    /// Today's offers: the group workouts of the planned session first, then events that can stand in for it.
    var eventOffers: [EventFit] {
        let now = training.now()
        return isSignedIn ? eventDay.offers.filter { $0.event.availability(at: now) != .closed } : []
    }

    /// The calendar everyone sees when nobody is signed in; signed in, it comes with the rider's refresh.
    func refreshEvents() async {
        if !isSignedIn { await training.refreshPublicEvents(account.pushAPI) }
    }

    /// Into the event's pen (or the field, joining late): a group workout rides its workout in ERG, a race or group ride
    /// rides the road. A stand-in rides for the planned session, so the plan counts it as that session.
    func joinEvent(_ event: RideEvent, penSeconds: Double? = nil) {
        guard let route = EngineRoutes.route(id: event.routeID) else { return }
        if !isSignedIn, event.kind == .groupWorkout { return showsSignIn = true }
        let fit = eventFit(event)
        // Joining is a sign-up on the server, so every device shows it; the ride doesn't wait for the answer.
        if isSignedIn, !eventDay.isSignedUp(event) { Task { _ = await training.signUp(for: event) } }
        let template = event.workoutID.flatMap(WorkoutLibrary.template(id:))
        let workout = event.kind == .groupWorkout
            ? template.map { RouteWorkout(steps: $0.steps(for: .indoor), ftp: training.ftp, physics: ridePhysics, route: route, startM: 0) }
            : nil
        zephyrRidePartner = nil
        zephyrRideWorkout = template.map { ($0, fit.session) }
        select(.zephyrRide)
        // A race's pen stands behind the route's start, so the line, and a summit finish, fall where the route puts them.
        let pen = event.kind == .race ? ride_event_pen_ahead_m(Int64(event.fieldSize)) : 0
        startZephyrRide(route: route, workout: workout, template: template, session: fit.session, startM: -pen, event: event)
        let toStart = event.start.timeIntervalSince(.now)
        zephyrRide?.openPen(seconds: penSeconds ?? max(0, toStart), session: event.kind == .groupWorkout ? nil : fit.session)
    }

    /// The event page's Join: `joinEvent` once the event's route is ready, so the main thread never measures it.
    func joinEventWhenReady(_ event: RideEvent, penSeconds: Double? = nil) async {
        guard let route = EngineRoutes.route(id: event.routeID), await readyToRide(route, title: event.name) else { return }
        joinEvent(event, penSeconds: penSeconds)
    }

    /// `-ZephyrEvent next-race|next-summit|next-group-ride|next-group-workout|<event id>`: joins it with the mock, its pen counting
    /// down `-ZephyrEventPenS` seconds (20 by default) rather than to its real start.
    func launchEvent(_ pick: String) async {
        await RouteWarmUp.shared.ready()
        let now = training.now()
        let kind: RideEvent.Kind? = switch pick {
        case "next-race": .race
        case "next-group-ride": .groupRide
        case "next-group-workout": .groupWorkout
        default: nil
        }
        let events = eventsToday + eventDay(on: now.addingTimeInterval(86_400)).events
        let summit = pick == "next-summit" ? events.first { $0.isSummitFinish && $0.start > now } : nil
        let event = summit ?? kind.map { kind in events.first { $0.kind == kind && $0.start > now } } ?? events.first { $0.id == pick }
        guard let event else { return }
        await joinEventWhenReady(event, penSeconds: LaunchOptions.eventPenSeconds)
        guard isMock, let mock = trainer as? MockTrainer else { return }
        mock.connect(MockTrainer.kickr)
        #if DEBUG
        if let script = LaunchOptions.rideScript { await play(script) }
        #endif
    }
}
