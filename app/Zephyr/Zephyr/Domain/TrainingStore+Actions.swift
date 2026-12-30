// Domain/TrainingStore+Actions.swift
// Zephyr
//
// The rider's changes, each asked of the backend, which plans: onboarding, settings, check-ins, swaps and edits, rides.

import Foundation
import ZephyrKit

extension TrainingStore {
    // MARK: - Profile

    /// The first plan from the rider's answers; false when the backend couldn't be asked.
    @discardableResult
    func completeOnboarding(_ answers: AthleteProfile, area: TrainingArea? = nil) async -> Bool {
        guard let fields = try? answers.jsonFields() else { return false }
        let answer = await replan { api in
            try await api.onboard(fields, timeZone: Calendar.training.timeZone.identifier, area: area)
        }
        return answer != nil && onboarded
    }

    /// Places by name for the training area; empty offline or when nothing matches.
    func places(named query: String) async -> [PlaceMatch] {
        guard let api, canAsk() else { return [] }
        return (try? await api.places(named: query)) ?? []
    }

    /// A settings change: the backend re-plans the rest of this week and everything after it.
    func updateProfile(_ change: (inout AthleteProfile) -> Void) async {
        var changed = profile
        change(&changed)
        // The rider profile reads a hand-set FTP only when it's newer than the 20-minute best.
        if changed.ftpOverride != answeredProfile.ftpOverride { changed.ftpSetAt = changed.ftpOverride == nil ? nil : now() }
        // Fields that don't replan go their own way; derived ones the backend keeps itself.
        guard var fields = try? changed.changedFields(since: answeredProfile) else { return }
        fields["look"] = nil
        fields["ftpPredictions"] = nil
        guard !fields.isEmpty else { return }
        await ask(.settings(fields))
    }

    /// The Garage's look: kept in the profile, without re-planning the week.
    func updateLook(_ look: RiderLook) async {
        guard look != profile.look, let value = try? JSONValue(encoding: look) else { return }
        await patch(["look": value])
    }

    /// Fields that don't replan, last write wins.
    private func patch(_ fields: [String: JSONValue]) async {
        guard let api, canAsk() else {
            onNotice?(Self.needsConnection)
            return
        }
        do {
            _ = try await api.patchProfile(fields, at: now())
            await refresh()
        } catch {
            onNotice?(error.localizedDescription)
        }
    }

    /// The morning check-in; a tired day may pause harder nudges, which the backend's replan does.
    func checkIn(_ feeling: Feeling) async {
        await send(.checkIn(day: now(), feeling: feeling, soreness: todaysSoreness))
    }

    func recordSoreness(_ soreness: Soreness) async {
        await send(.checkIn(day: now(), feeling: todaysFeeling, soreness: soreness))
    }

    /// The check-in's second question, kept per workout family in the profile, so every length of the session keeps it.
    func setMaxSustainableEffort(_ on: Bool, for template: WorkoutTemplate) async {
        await updateProfile { $0.setMaxSustainableEffort(on, for: template.family) }
    }

    /// The iPhone's Health days, reduced to daily summaries; readiness reads them on the backend.
    func recordHealth(_ days: [HealthDay]) async {
        guard !days.isEmpty else { return }
        await send(.health(days))
    }

    /// Health turned off: what waited to go up goes nowhere, and the backend forgets what it has.
    func clearHealth() async {
        dropPendingHealth()
        await send(.clearHealth)
    }

    // MARK: - Plan

    /// Extends the plan ahead and reconciles this week with what was actually done.
    func refreshPlan() async { await ask(.replanFromRides) }

    /// "Ease the next days": the tired replan.
    func replanTired() async { await ask(.ease) }

    func swap(_ option: SwapOption, session: PlannedSession, reason: String) async {
        await ask(.swap(sessionID: session.id, option: option.id, reason: reason))
    }

    func revertSwap(session: PlannedSession) async { await ask(.undoSwap(sessionID: session.id)) }

    /// Puts weeks back as an earlier answer held them, for Undo.
    func restore(_ weeks: [TrainingWeek]) async {
        guard !weeks.isEmpty else { return }
        await ask(.restore(Array(weeks.prefix(8))))
    }

    /// Swaps a planned ride for the next similar workout; nil when there's nothing comparable.
    @discardableResult
    func shuffle(_ session: PlannedSession) async -> WorkoutTemplate? {
        // A fitness test is never swapped; Today doesn't offer it.
        guard session.rideTemplate?.test == nil else { return nil }
        guard let applied = await ask(.anotherLikeThis(sessionID: session.id)) else { return nil }
        return applied.workoutId.flatMap { WorkoutLibrary.template(id: $0) }
    }

    func setVariant(_ variant: RideVariant, for session: PlannedSession) async {
        await ask(.setVariant(sessionID: session.id, variant: variant))
    }

    func skip(_ session: PlannedSession) async -> PlanOpAnswer.Applied? { await ask(.skip(sessionID: session.id)) }

    func move(_ session: PlannedSession, to day: Date) async -> PlanOpAnswer.Applied? {
        await ask(.move(sessionID: session.id, to: day))
    }

    func schedule(_ template: WorkoutTemplate, on day: Date) async -> PlanOpAnswer.Applied? {
        await ask(.schedule(workoutID: template.id, day: day))
    }

    // MARK: - Activities

    /// Rides from this device or a provider: the backend scores them, drops duplicates and replans. Returns how many
    /// it took; offline they wait, and count when sent.
    @discardableResult
    func addActivities(_ incoming: [Activity]) async -> Int {
        let fresh = incoming.filter { ride in !activities.contains { $0.id == ride.id && $0 == ride } }
        guard !fresh.isEmpty else { return 0 }
        let before = Set(activities.map(\.id))
        for ride in fresh { await send(.activity(ride)) }
        return Set(activities.map(\.id)).subtracting(before).count
    }

    /// A Worker-linked provider's rides since `after`, imported by the backend; how many it added, nil when it couldn't.
    func importRides(_ provider: ProviderID, after: Date) async -> Int? {
        await replan { try await $0.importRides(provider, after: after) }?.added
    }

    /// A ride file (.fit, .gpx, .tcx) read by the backend into the history, replanned from and sent on to the connected
    /// providers that take rides; nil when it couldn't be asked or the file was refused (the notice says why).
    func importRideFile(_ data: Data, fileName: String) async -> RideImportAnswer? {
        var imported: RideImportAnswer?
        await replan { api in
            let answer = try await api.importRide(data, fileName: fileName)
            imported = answer
            return answer.replan
        }
        return imported
    }

    /// The rider's effort rating: a strength session's sets its load, a ride's calibrates RPE to TSS once there are 20.
    func rateActivity(id: String, rpe: Int) async {
        await replan { try await $0.rateActivity(id: id, rpe: rpe) }
    }

    /// Removes it everywhere; it's never imported again.
    func deleteActivity(id: String) async {
        guard await replan({ try await $0.deleteActivity(id: id) }) != nil else { return }
        forgetLocally(id)
    }

    func logStrength(_ log: StrengthLog, sessionID: String?) async -> Activity {
        let template = StrengthLibrary.session(id: log.templateID)
        let activity = Activity(
            id: "strength-\(log.id)", source: .zephyr, name: template?.name ?? "Strength", sport: .strength,
            startDate: log.performedAt, durationSec: log.durationMinutes * 60, strength: log, plannedSessionID: sessionID)
        keepLocally(activity)
        await send(.strength(log, sessionID: sessionID))
        return activities.first { $0.id == activity.id } ?? activity
    }
}
