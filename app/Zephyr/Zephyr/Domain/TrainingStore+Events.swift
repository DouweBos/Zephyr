// Domain/TrainingStore+Events.swift
// Zephyr
//
// Zephyr Ride's calendar from its server, kept with the rider's other answers so it shows offline: today's and
// tomorrow's events, how each fits the plan, and sign-ups.

import Foundation
import ZephyrKit

extension TrainingStore {
    /// The calendar days the apps show: today and tomorrow, local to the rider.
    func eventDayKeys() -> [String] {
        let today = now()
        return [today, Calendar.training.date(byAdding: .day, value: 1, to: today) ?? today].map { ISO8601.day($0) }
    }

    /// Today's and tomorrow's calendars for the signed-in rider.
    func fetchEventDays(_ api: ZephyrAPI) async throws -> [EventsAnswer] {
        let keys = eventDayKeys()
        async let today = api.events(day: keys[0])
        async let tomorrow = api.events(day: keys[1])
        return try await [today, tomorrow]
    }

    /// Signed out: the calendar everyone sees, without fits. Keeps the last answer when the server can't be reached.
    func refreshPublicEvents(_ api: ZephyrAPI) async {
        let keys = eventDayKeys()
        async let today = api.worldEvents(day: keys[0])
        async let tomorrow = api.worldEvents(day: keys[1])
        guard let answers = try? await [today, tomorrow] else { return }
        takeEventDays(answers)
    }

    /// Signs the rider up for `event`; the calendar then says so. Nil (and why) when the server refused or was out of reach.
    func signUp(for event: RideEvent) async -> EventSignupAnswer? {
        guard let api, canAsk() else { return nil }
        do {
            let answer = try await api.signUp(eventID: event.id)
            takeEventDays(try await fetchEventDays(api))
            persist()
            return answer
        } catch {
            return nil
        }
    }
}
