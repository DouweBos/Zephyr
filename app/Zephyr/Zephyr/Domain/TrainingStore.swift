// Domain/TrainingStore.swift
// Zephyr
//
// The rider's profile, plan and history, and everything derived from them: load, fitness, eFTP, today's sessions.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class TrainingStore {
    private(set) var profile: AthleteProfile
    private(set) var onboarded: Bool
    private(set) var plan: TrainingPlan
    private(set) var activities: [Activity]
    /// The rider's own workouts from the builder, newest first.
    var customWorkouts: [CustomWorkout] = []
    /// What the last re-plan changed, shown once on Today.
    private(set) var lastChanges: [ReplanChange] = []
    /// The day the rider turned down a longer ride, so it isn't offered again that day.
    var dismissedAddedLoadDay: String?
    private(set) var fitnessSeries: [FitnessPoint] = []
    private(set) var estimate: CriticalPowerEstimate
    /// Fitted from a year of the rider's rides; nil until there's a year, or when the default fits as well.
    private(set) var fittedFatigueDays: Double?
    /// XP, level, achievements and badges, derived from the history and the plan after every change.
    private(set) var progression = Progression.empty
    @ObservationIgnored private var awaitsRoutes = false
    /// Tests and previews compute progression at once so they're deterministic; the app catches up once the island is built.
    static var waitsForRoutes = !LaunchOptions.isSandboxed
    @ObservationIgnored private let waitsForRoutes = TrainingStore.waitsForRoutes
    @ObservationIgnored var changes: [String: Date]
    /// Imported rides scored against their sessions, so a detail doesn't search the streams again on every draw.
    @ObservationIgnored var complianceCache: [String: WorkoutCompliance?] = [:]
    /// Called after every change made on this device, so the session can schedule a sync.
    @ObservationIgnored var onLocalChange: (() -> Void)?
    /// Set while sync applies pulled records: those aren't local changes to push back.
    @ObservationIgnored var applyingRemote = false
    @ObservationIgnored private let store: LocalStoring
    @ObservationIgnored let now: () -> Date

    init(store: LocalStoring, now: @escaping () -> Date = { .now }) {
        self.store = store
        self.now = now
        let snapshot = store.load() ?? .empty
        profile = snapshot.profile
        onboarded = snapshot.onboarded
        activities = snapshot.activities
        changes = snapshot.changes
        customWorkouts = snapshot.customWorkouts
        WorkoutLibrary.register(snapshot.customWorkouts)
        estimate = CriticalPower.estimate(curve: [:])
        plan = snapshot.plan ?? TrainingPlan(anchor: Calendar.training.startOfWeek(for: now()), weeks: [])
        recompute()
        if onboarded { refreshPlan() }
    }

    /// A new catalog arrived: fill in weeks that couldn't be planned without one.
    func catalogDidChange() {
        if onboarded { refreshPlan() }
    }

    // MARK: - Derived

    /// The FTP everything is scaled to: the rider's own number, else the estimate, else a conservative default.
    var ftp: Double {
        if let override = profile.ftpOverride, override > 0 { return override }
        return estimate.eFTP > 0 ? estimate.eFTP : 200
    }

    var today: FitnessPoint? { fitnessSeries.last }

    /// Fitness carried through the planned weeks; computed, so every replan, swap or skip redraws it.
    var fitnessForecast: [FitnessPoint] {
        guard let today else { return [] }
        return FitnessForecast.project(from: today, plan: plan, fatigueDays: fatigueDays)
    }
    var form: Double { today?.form ?? 0 }
    var formState: FormState { FormState(form: form) }
    var currentWeek: TrainingWeek? { plan.week(containing: now()) }

    var todaysSessions: [PlannedSession] {
        currentWeek?.sessions(on: now()).filter { $0.status != .skipped } ?? []
    }

    /// The next few planned sessions after today, for the "coming up" list.
    var upcoming: [PlannedSession] {
        let tomorrow = Calendar.training.startOfDay(for: now()).addingTimeInterval(86_400)
        return plan.weeks.flatMap(\.sessions)
            .filter { $0.date >= tomorrow && $0.status == .planned }
            .sorted { $0.date < $1.date }
    }

    func session(id: String) -> PlannedSession? { plan.session(id: id) }
    func activity(id: String?) -> Activity? { id.flatMap { id in activities.first { $0.id == id } } }
    func week(containing session: PlannedSession) -> TrainingWeek? { plan.week(containing: session.date) }

    var powerCurve90: [Int: Double] { PowerCurve.curve(for: activities, since: now().addingTimeInterval(-90 * 86_400)) }
    var powerCurveAllTime: [Int: Double] { PowerCurve.curve(for: activities, since: .distantPast) }

    /// FTP in about four weeks if the plan is ridden: shown beside the estimate, never used for zones or the planner.
    var ftpPrediction: FTPPrediction? {
        FTPPredictor.predict(currentFTP: ftp, history: ftpHistory(), fitness: fitnessSeries, forecast: fitnessForecast,
                             tuning: FTPPredictionLog.tuning(profile.ftpPredictions ?? []))
    }

    func ftpHistory(weeks: Int = 16) -> [(Date, Double)] {
        CriticalPower.history(activities: activities, weeks: weeks, endingAt: now())
    }

    /// Done and planned load per week, for the weekly load chart.
    func weeklyLoad(weeks: Int = 12) -> [WeeklyLoad] {
        let calendar = Calendar.training
        let current = calendar.startOfWeek(for: now())
        return (-(weeks - 3)...2).compactMap { offset in
            guard let start = calendar.date(byAdding: .day, value: 7 * offset, to: current),
                  let end = calendar.date(byAdding: .day, value: 7, to: start) else { return nil }
            let done = activities.filter { $0.startDate >= start && $0.startDate < end }.reduce(0) { $0 + ($1.tss ?? 0) }
            let planned = plan.weeks.first { calendar.isDate($0.start, inSameDayAs: start) }?.plannedTSS ?? 0
            return WeeklyLoad(start: start, done: done, planned: planned)
        }
    }

    // MARK: - Profile and plan

    func completeOnboarding(_ profile: AthleteProfile) {
        self.profile = profile
        self.profile.updatedAt = now()
        if profile.ftpOverride != nil { self.profile.ftpSetAt = now() }
        onboarded = true
        plan = TrainingPlan(anchor: Calendar.training.startOfWeek(for: now()), weeks: [])
        plan = PlanGenerator.extend(nil, profile: profile, fitness: today?.fitness ?? 0, today: now())
        markChanged("settings", "settings")
        markChanged("plan", plan.id)
        persist()
    }

    /// A settings change re-plans the rest of this week and everything after it.
    func updateProfile(_ change: (inout AthleteProfile) -> Void) {
        let ftp = profile.ftpOverride
        change(&profile)
        profile.updatedAt = now()
        // The rider profile reads a hand-set FTP only when it's newer than the 20-minute best.
        if profile.ftpOverride != ftp { profile.ftpSetAt = profile.ftpOverride == nil ? nil : now() }
        markChanged("settings", "settings")
        recompute()
        guard onboarded else { return persist() }
        plan = PlanGenerator.regenerateCurrentWeek(plan, profile: profile, fitness: today?.fitness ?? 0, today: now())
        markChanged("plan", plan.id)
        persist()
    }

    /// The Garage's look: kept in the profile so it syncs, without re-planning the week.
    func updateLook(_ look: RiderLook) {
        guard look != profile.look else { return }
        profile.look = look
        profile.updatedAt = now()
        markChanged("settings", "settings")
        persist()
    }

    /// The morning check-in: kept in the profile so it syncs, without re-planning the week.
    func checkIn(_ feeling: Feeling) {
        profile.checkIn(feeling, on: now())
        profile.updatedAt = now()
        markChanged("settings", "settings")
        persist()
        // A tired day pauses harder nudges for a few days; nothing else in the plan moves.
        if feeling.rawValue <= Feeling.tired.rawValue, currentWeek?.sessions.contains(where: { $0.nudgedHarder == true }) == true {
            refreshPlan()
        }
    }

    /// The check-in's second question; kept beside it in the profile, without re-planning the week.
    /// Kept per workout family in the profile, so replans and every length of the session keep it.
    func setMaxSustainableEffort(_ on: Bool, for template: WorkoutTemplate) {
        updateProfile { $0.setMaxSustainableEffort(on, for: template.family) }
    }

    func recordSoreness(_ soreness: Soreness) {
        profile.recordSoreness(soreness, on: now())
        profile.updatedAt = now()
        markChanged("settings", "settings")
        persist()
    }

    /// Today's health markers from the iPhone: kept in the profile so they sync, without re-planning the week.
    func recordHealth(_ markers: [HealthMarker]) {
        guard profile.recordHealth(markers, on: now()) else { return }
        profile.updatedAt = now()
        markChanged("settings", "settings")
        persist()
    }

    /// Logs this week's FTP prediction and checks those whose day has come; it syncs in the profile.
    func refreshPredictionLog() {
        var log = profile.ftpPredictions ?? []
        guard FTPPredictionLog.update(&log, prediction: ftpPrediction, currentFTP: ftp, eFTP: estimate.eFTP, today: now())
        else { return }
        profile.ftpPredictions = log
        profile.updatedAt = now()
        markChanged("settings", "settings")
        persist()
    }

    /// Health turned off: every synced marker goes.
    func clearHealth() {
        guard profile.health != nil else { return }
        profile.health = nil
        profile.updatedAt = now()
        markChanged("settings", "settings")
        persist()
    }

    /// At a block's end "Train my limiter" steps back, so the rider isn't nudged at one weakness indefinitely.
    func endLimiterIfBlockOver() {
        guard profile.endLimiterIfBlockOver(today: now()) else { return }
        profile.updatedAt = now()
        markChanged("settings", "settings")
    }

    /// Extends the plan ahead and reconciles this week with what was actually done.
    func refreshPlan(tired: Bool = false) {
        endLimiterIfBlockOver()
        plan = PlanGenerator.extend(plan, profile: profile, fitness: today?.fitness ?? 0, today: now())
        if let week = currentWeek {
            let (replanned, changes) = Replanner.replan(week: week, activities: activities, today: now(), profile: profile, tired: tired,
                                                        readiness: readiness?.level)
            if replanned != week {
                plan.update(replanned)
                markChanged("plan", plan.id)
            }
            if !changes.isEmpty { lastChanges = changes }
        }
        refreshProgression()
        persist()
    }

    func replanTired() { refreshPlan(tired: true) }

    func refreshProgression() {
        // Badges need the island's routes: until they're built off the main thread, keep what's shown and catch up after.
        guard RouteWarmUp.shared.isReady || !waitsForRoutes else {
            guard !awaitsRoutes else { return }
            awaitsRoutes = true
            Task {
                await RouteWarmUp.shared.ready()
                awaitsRoutes = false
                refreshProgression()
            }
            return
        }
        progression = Progression.compute(activities: activities, plan: plan, now: now())
    }

    /// Whether the rider's level has unlocked a Garage choice.
    func isUnlocked(_ item: GarageItem) -> Bool { GarageUnlocks.isUnlocked(item, at: progression.level.number) }
    func dismissChanges() { lastChanges = [] }

    // MARK: - Swaps

    func swap(_ option: SwapOption, session: PlannedSession, reason: String) {
        guard var week = week(containing: session) else { return }
        week = SwapAdvisor.apply(option, to: session.id, in: week, reason: reason, profile: profile)
        plan.update(week)
        markChanged("plan", plan.id)
        persist()
    }

    /// Puts a reworked week into the plan, for changes made outside this file.
    func update(_ week: TrainingWeek) {
        plan.update(week)
        markChanged("plan", plan.id)
        persist()
    }

    func revertSwap(session: PlannedSession) {
        guard var week = week(containing: session) else { return }
        week = SwapAdvisor.revert(session.id, in: week)
        plan.update(week)
        markChanged("plan", plan.id)
        persist()
    }

    /// Swaps a planned ride for the next similar workout; nil when there's nothing comparable.
    @discardableResult
    func shuffle(_ session: PlannedSession) -> WorkoutTemplate? {
        guard session.status == .planned, let template = session.rideTemplate,
              var week = week(containing: session), let index = week.sessions.firstIndex(where: { $0.id == session.id }) else { return nil }
        let variant = session.kind.variant ?? .outdoor
        // Aim at the day's slot the way the planner did, so repeated shuffles don't drift shorter.
        let others = week.sessions(on: session.date).filter { $0.id != session.id }.reduce(0) { $0 + $1.durationMinutes }
        let slot = profile.minutes(on: Weekday(date: session.date)) - others
        let aim = profile.focus == .climbing || profile.focus == .endurance ? 95 : 80
        let minutes = session.isKey ? max(min(slot, aim), 30) : session.durationMinutes
        guard let next = WorkoutSuggester.next(after: template, minutes: minutes, variant: variant) else { return nil }
        week.sessions[index].kind = .ride(templateID: next.id, variant: variant)
        week.sessions[index].durationMinutes = next.durationMinutes(for: variant)
        week.sessions[index].plannedTSS = next.tss(for: variant)
        plan.update(week)
        markChanged("plan", plan.id)
        persist()
        return next
    }

    func setVariant(_ variant: RideVariant, for session: PlannedSession) {
        guard var week = week(containing: session), let index = week.sessions.firstIndex(where: { $0.id == session.id }),
              let template = WorkoutLibrary.template(id: session.kind.templateID) else { return }
        week.sessions[index].kind = .ride(templateID: template.id, variant: variant)
        week.sessions[index].durationMinutes = template.durationMinutes(for: variant)
        week.sessions[index].plannedTSS = template.tss(for: variant)
        plan.update(week)
        markChanged("plan", plan.id)
        persist()
    }

    // MARK: - Activities

    /// Adds activities from any source, scoring them and dropping duplicates of the same ride from another service.
    @discardableResult
    func addActivities(_ incoming: [Activity]) -> Int {
        var added = 0
        for activity in incoming where !isDeleted(activity.id) {
            let (scored, _) = TrainingLoad.score(activity, ftp: ftp, profile: profile)
            if let index = activities.firstIndex(where: { $0.id == scored.id }) {
                activities[index] = scored
                continue
            }
            if let dup = activities.firstIndex(where: { isSameRide($0, scored) }) {
                // Keep whichever has more data; streams beat summaries.
                if (scored.streams != nil && activities[dup].streams == nil) || (scored.hasPower && !activities[dup].hasPower) {
                    // The replaced id becomes a tombstone, so other devices swap it too.
                    activities[dup] = scored
                    markChanged(Self.changeKind(scored), scored.id)
                }
                continue
            }
            activities.append(scored)
            markChanged(Self.changeKind(scored), scored.id)
            added += 1
        }
        activities.sort { $0.startDate < $1.startDate }
        recompute()
        refreshPlan()
        refreshLimiter()
        refreshPredictionLog()
        return added
    }

    /// The rider's effort rating: a strength session's sets its load, a ride's calibrates RPE to TSS once there are 20.
    func rateActivity(id: String, rpe: Int) {
        guard let index = activities.firstIndex(where: { $0.id == id }) else { return }
        if activities[index].strength != nil {
            activities[index].strength?.sessionRPE = Double(rpe)
            activities[index].strength?.updatedAt = now()
        } else {
            activities[index].sessionRPE = Double(rpe)
        }
        let calibration = RPECalibration.fit(activities: activities)
        if calibration != profile.rpeCalibration {
            profile.rpeCalibration = calibration
            profile.updatedAt = now()
            markChanged("settings", "settings")
        }
        // Other devices rescore their strength sessions from the synced calibration, so only this one is sent.
        for i in activities.indices where activities[i].strength != nil {
            activities[i] = TrainingLoad.score(activities[i], ftp: ftp, profile: profile).0
        }
        markChanged(Self.changeKind(activities[index]), id)
        recompute()
        refreshPlan()
        persist()
    }

    /// Removes an activity here and, through its tombstone, on every synced device; it's never re-imported.
    func deleteActivity(id: String) {
        guard let index = activities.firstIndex(where: { $0.id == id }) else { return }
        let removed = activities.remove(at: index)
        markChanged(Self.changeKind(removed), id)
        recompute()
        refreshPlan()
        refreshLimiter()
    }

    /// A tombstone: the activity changed here or in sync, and is gone.
    func isDeleted(_ id: String) -> Bool {
        (changes["workout:\(id)"] != nil || changes["strength:\(id)"] != nil) && !activities.contains { $0.id == id }
    }

    /// Strength logs sync as their own record kind, so the change key carries it for tombstones too.
    static func changeKind(_ activity: Activity) -> String { activity.strength == nil ? "workout" : "strength" }

    func logStrength(_ log: StrengthLog, sessionID: String?) -> Activity {
        let template = StrengthLibrary.session(id: log.templateID)
        let activity = Activity(
            id: "strength-\(log.id)", source: .zephyr, name: template?.name ?? "Strength", sport: .strength,
            startDate: log.performedAt, durationSec: log.durationMinutes * 60, strength: log, plannedSessionID: sessionID)
        addActivities([activity])
        return activities.first { $0.id == activity.id } ?? activity
    }

    private func isSameRide(_ lhs: Activity, _ rhs: Activity) -> Bool {
        lhs.source != rhs.source && lhs.sport == rhs.sport && abs(lhs.startDate.timeIntervalSince(rhs.startDate)) < 180
            && abs(lhs.durationSec - rhs.durationSec) < 300
    }

    // MARK: - Plumbing

    /// The rider's own setting, else the constant fitted from their year, else the conventional 7 days.
    var fatigueDays: Double {
        profile.fatigueDays == nil ? fittedFatigueDays ?? FitnessModel.fatigueDays : profile.fatigueTimeConstant
    }

    func recompute() {
        estimate = CriticalPower.estimate(activities: activities, now: now())
        fittedFatigueDays = FatigueFit.fit(activities: activities, now: now())
        let start = activities.first?.startDate ?? now()
        fitnessSeries = FitnessModel.series(activities: activities, from: start, through: now(), fatigueDays: fatigueDays)
    }

    func markChanged(_ kind: String, _ id: String) {
        changes["\(kind):\(id)"] = now()
        if !applyingRemote { onLocalChange?() }
    }

    func persist() {
        store.save(LocalSnapshot(profile: profile, onboarded: onboarded, plan: plan, activities: activities, changes: changes,
                                 customWorkouts: customWorkouts))
    }

    /// Replaces local state wholesale, for sync pulls and the mock session.
    func replace(profile: AthleteProfile? = nil, plan: TrainingPlan? = nil, activities: [Activity]? = nil, onboarded: Bool? = nil) {
        if let profile { self.profile = profile }
        if let plan { self.plan = plan }
        if let activities { self.activities = activities.sorted { $0.startDate < $1.startDate } }
        if let onboarded { self.onboarded = onboarded }
        recompute()
        refreshProgression()
        persist()
    }
}

struct WeeklyLoad: Identifiable, Hashable {
    let start: Date
    let done: Double
    let planned: Double
    var id: Date { start }
}
