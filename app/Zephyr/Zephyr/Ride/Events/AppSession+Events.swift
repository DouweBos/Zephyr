// Ride/Events/AppSession+Events.swift
// Zephyr
//
// Zephyr Ride's events: today's calendar with the planned session's group workouts in it, how each fits the plan, and
// joining one, into its pen or straight into the field.

import Foundation
import RideEngineC
import ZephyrKit

extension AppSession {
    /// Today's planned ride and its workout, which the calendar's group workouts of its category ride.
    var plannedRideForEvents: (session: PlannedSession, template: WorkoutTemplate)? {
        guard isSignedIn, let session = training.todaysSessions.first(where: { $0.kind.isRide && $0.status == .planned }),
              let template = session.rideTemplate else { return nil }
        return (session, template)
    }

    /// Today's calendar, start to end.
    var eventsToday: [RideEvent] { EventSchedule.events(on: training.now(), planned: plannedRideForEvents) }

    /// Tomorrow's sessions, for the warning that a hard event eases tomorrow.
    private var tomorrowsSessions: [PlannedSession] {
        let tomorrow = Calendar.training.date(byAdding: .day, value: 1, to: training.now()) ?? training.now()
        return training.plan.weeks.flatMap(\.sessions).filter { Calendar.training.isDate($0.date, inSameDayAs: tomorrow) }
    }

    /// How `event` sits with today's plan; signed out there's no plan to fit.
    func eventFit(_ event: RideEvent) -> EventFit {
        EventPlanner.fit(event, sessions: isSignedIn ? training.todaysSessions : [], tomorrow: isSignedIn ? tomorrowsSessions : [],
                         ftp: training.ftp, kg: training.profile.weightKg)
    }

    /// Today's offers: the group workouts of the planned session first, then events that can stand in for it.
    var eventOffers: [EventFit] {
        guard isSignedIn else { return [] }
        return EventPlanner.offers(eventsToday, sessions: training.todaysSessions, tomorrow: tomorrowsSessions, at: training.now(),
                                   ftp: training.ftp, kg: training.profile.weightKg)
    }

    /// Into the event's pen (or the field, joining late): a group workout rides its workout in ERG, a race or group ride
    /// rides the road. A stand-in rides for the planned session, so the plan counts it as that session.
    func joinEvent(_ event: RideEvent, penSeconds: Double? = nil) {
        guard let route = event.route else { return }
        if !isSignedIn, event.kind == .groupWorkout { return showsSignIn = true }
        let fit = eventFit(event)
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
        guard let route = event.route, await readyToRide(route, title: event.name) else { return }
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
        let events = eventsToday + EventSchedule.events(on: now.addingTimeInterval(86_400))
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
