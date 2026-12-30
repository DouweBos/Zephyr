// Domain/TrainingStore.swift
// Zephyr
//
// The rider's profile, plan and history as the backend last answered, cached so Zephyr opens and rides offline, and
// what the dashboard derives from them: load, fitness, eFTP, today's sessions. Every plan change is asked of the backend.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class TrainingStore {
    private(set) var profile: AthleteProfile
    private(set) var onboarded: Bool
    private(set) var plan: TrainingPlan
    /// The plan revision the backend last answered; ops are asked against it.
    private(set) var revision: Int
    private(set) var activities: [Activity]
    /// The rider's own workouts from the builder, newest first.
    private(set) var customWorkouts: [CustomWorkout] = []
    /// Today's planning advice from the engine: readiness's offers, weather swaps, the block's next landmark.
    private(set) var todayAnswer: TodayAnswer?
    /// What the last replan said it changed, shown once on Today.
    private(set) var lastChanges: [String] = []
    /// The day the rider turned down a longer ride, so it isn't offered again that day.
    var dismissedAddedLoadDay: String?
    private(set) var fitnessSeries: [FitnessPoint] = []
    private(set) var estimate: CriticalPowerEstimate
    /// Fitted from a year of the rider's rides; nil until there's a year, or when the default fits as well.
    private(set) var fittedFatigueDays: Double?
    /// XP, level, achievements and badges, derived from the history and the plan after every change.
    private(set) var progression = Progression.empty
    /// When the backend last answered; nil before it ever has.
    private(set) var refreshedAt: Date?
    /// The last ask failed for want of a connection: the screens say their plan is as of `refreshedAt`.
    private(set) var isOffline = false
    private(set) var isRefreshing = false
    /// A plan change is on its way to the backend.
    private(set) var isAsking = false
    @ObservationIgnored private(set) var pending: [PendingWrite]
    /// Settings typed in a form: shown at once, sent once the typing stops.
    @ObservationIgnored private var profileEdit: Task<Void, Never>?
    /// The profile as the backend last answered it; settings ops send what differs from it.
    @ObservationIgnored private(set) var answeredProfile: AthleteProfile
    @ObservationIgnored private var awaitsRoutes = false
    /// Tests and previews compute progression at once so they're deterministic; the app catches up once the island is built.
    static var waitsForRoutes = !LaunchOptions.isSandboxed
    @ObservationIgnored private let waitsForRoutes = TrainingStore.waitsForRoutes
    /// Imported rides scored against their sessions, so a detail doesn't search the streams again on every draw.
    @ObservationIgnored var complianceCache: [String: WorkoutCompliance?] = [:]
    /// The backend, and whether it can be asked now (signed in).
    @ObservationIgnored var api: ZephyrAPI?
    @ObservationIgnored var canAsk: () -> Bool = { true }
    /// Called after each change the backend took, so calendars and devices follow the plan.
    @ObservationIgnored var onChange: (() -> Void)?
    /// Says why an ask didn't change anything, as the session's toast.
    @ObservationIgnored var onNotice: ((String) -> Void)?
    /// Why the last ask changed nothing: the backend's reason, or that it couldn't be reached.
    @ObservationIgnored private(set) var lastRefusal: String?
    @ObservationIgnored private let store: LocalStoring
    @ObservationIgnored let now: () -> Date

    init(store: LocalStoring, now: @escaping () -> Date = { .now }) {
        self.store = store
        self.now = now
        let snapshot = store.load() ?? .empty
        profile = snapshot.profile
        answeredProfile = snapshot.profile
        onboarded = snapshot.onboarded
        activities = snapshot.activities.sorted { $0.startDate < $1.startDate }
        revision = snapshot.revision
        customWorkouts = snapshot.customWorkouts
        todayAnswer = snapshot.today
        refreshedAt = snapshot.refreshedAt
        pending = snapshot.pending
        WorkoutLibrary.register(snapshot.customWorkouts)
        estimate = CriticalPower.estimate(curve: [:])
        plan = snapshot.plan ?? TrainingPlan(anchor: Calendar.training.startOfWeek(for: now()), weeks: [])
        recompute()
        refreshProgression()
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

    /// The rider's own setting, else the constant fitted from their year, else the conventional 7 days.
    var fatigueDays: Double {
        profile.fatigueDays == nil ? fittedFatigueDays ?? FitnessModel.fatigueDays : profile.fatigueTimeConstant
    }

    /// Whether the Garage's choice is unlocked at the rider's level.
    func isUnlocked(_ item: GarageItem) -> Bool { GarageUnlocks.isUnlocked(item, at: progression.level.number) }
    func dismissChanges() { lastChanges = [] }

    // MARK: - Asking the backend

    /// Sends what waited for a connection, then takes the backend's profile, plan, history, workouts and Today.
    func refresh() async {
        guard let api, canAsk(), !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        await flushPending()
        do {
            async let profileAnswer = api.profile()
            async let planAnswer = api.plan()
            async let history = api.activities()
            async let workouts = api.customWorkouts()
            let (answer, plan, list, customs) = try await (profileAnswer, planAnswer, history, workouts)
            take(answer)
            take(plan)
            takeActivities(list)
            takeCustomWorkouts(customs)
            todayAnswer = try? await api.today()
            answered()
        } catch {
            failed(error)
        }
    }

    /// A settings form's change: on screen at once, asked of the backend when the rider pauses.
    func editProfile(_ new: AthleteProfile, settle: Duration = .milliseconds(800)) {
        profile = new
        profileEdit?.cancel()
        profileEdit = Task { [weak self] in
            try? await Task.sleep(for: settle)
            guard !Task.isCancelled, let self else { return }
            await self.updateProfile { $0 = new }
        }
    }

    /// One plan op; nil (and the reason shown) when the backend refused it or couldn't be reached.
    @discardableResult
    func ask(_ op: PlanOp) async -> PlanOpAnswer.Applied? {
        guard let api = askable() else { return nil }
        lastRefusal = nil
        isAsking = true
        defer { isAsking = false }
        do {
            switch try await api.planOp(op, baseRevision: revision) {
            case .applied(let applied):
                take(applied.plan)
                if !applied.messages.isEmpty { lastChanges = applied.messages }
                await refreshAfterChange()
                return applied
            case .refused(let reason):
                lastRefusal = reason
                onNotice?(reason)
                return nil
            }
        } catch {
            failed(error)
            return nil
        }
    }

    /// A write whose answer may carry a replanned plan.
    @discardableResult
    func replan(_ write: (ZephyrAPI) async throws -> ReplanAnswer) async -> ReplanAnswer? {
        guard let api = askable() else { return nil }
        do {
            let answer = try await write(api)
            if let plan = answer.plan { take(plan) }
            await refreshAfterChange()
            return answer
        } catch {
            failed(error)
            return nil
        }
    }

    private func askable() -> ZephyrAPI? {
        guard let api, canAsk() else {
            lastRefusal = Self.needsConnection
            onNotice?(Self.needsConnection)
            return nil
        }
        return api
    }

    static let needsConnection = "Needs a connection: Zephyr plans on its server, and will once it can reach it."

    /// After a change the profile (a settings op), the history (a rescore) and Today's advice may differ too.
    private func refreshAfterChange() async {
        defer { onChange?() }
        guard let api else { return }
        if let answer = try? await api.profile() { take(answer) }
        if let list = try? await api.activities() { takeActivities(list) }
        todayAnswer = try? await api.today()
        answered()
    }

    private func answered() {
        isOffline = false
        refreshedAt = now()
        recompute()
        refreshProgression()
        persist()
    }

    private func failed(_ error: Error) {
        let offline = error is URLError
        isOffline = offline
        lastRefusal = offline ? Self.needsConnection : "Couldn't reach Zephyr: \(error.localizedDescription)"
        onNotice?(lastRefusal ?? "")
    }

    private func take(_ answer: ProfileAnswer) {
        profile = answer.profile
        answeredProfile = answer.profile
        onboarded = answer.onboarded
    }

    private func take(_ answer: PlanAnswer) {
        revision = answer.revision
        if let plan = answer.plan { self.plan = plan }
    }

    /// The backend's history without streams: rides kept here keep theirs.
    private func takeActivities(_ list: [Activity]) {
        let local = Dictionary(activities.map { ($0.id, $0) }) { first, _ in first }
        let waiting = pending.compactMap { if case .activity(let ride) = $0 { ride } else { nil } }
        var merged = list.map { remote in
            guard remote.streams == nil, let streams = local[remote.id]?.streams else { return remote }
            var ride = remote
            ride.streams = streams
            return ride
        }
        merged += waiting.filter { ride in !merged.contains { $0.id == ride.id } }
        activities = merged.sorted { $0.startDate < $1.startDate }
        complianceCache = [:]
    }

    private func takeCustomWorkouts(_ workouts: [CustomWorkout]) {
        customWorkouts.filter { old in !workouts.contains { $0.id == old.id } }.forEach { WorkoutLibrary.unregister(id: $0.id) }
        customWorkouts = workouts.sorted { $0.updatedAt > $1.updatedAt }
        WorkoutLibrary.register(workouts)
    }

    /// Writes that waited for a connection, in order; one that fails stays for next time, with the ones after it.
    private func flushPending() async {
        guard let api else { return }
        while let write = pending.first {
            do {
                let answer: ReplanAnswer?
                switch write {
                case .activity(let ride): answer = try await api.putActivity(ride)
                case .strength(let log, let session): answer = try await api.putStrength(log, sessionID: session)
                case .checkIn(let day, let feeling, let soreness): answer = try await api.checkIn(on: day, feeling: feeling, soreness: soreness)
                case .health(let days): try await api.putHealthDays(days); answer = nil
                case .clearHealth: try await api.deleteHealthDays(); answer = nil
                }
                if let plan = answer?.plan { take(plan) }
                if let messages = answer?.messages, !messages.isEmpty { lastChanges = messages }
                pending.removeFirst()
                persist()
            } catch let error as APIError {
                // The backend refused it: sending it again won't change that.
                pending.removeFirst()
                persist()
                onNotice?(error.localizedDescription)
            } catch {
                isOffline = error is URLError
                return
            }
        }
    }

    /// Keeps a write that can wait, sends it when it can, and says whether the backend has it.
    @discardableResult
    func send(_ write: PendingWrite) async -> Bool {
        if case .activity(let ride) = write { keepLocally(ride) }
        pending.append(write)
        persist()
        guard api != nil, canAsk() else { return false }
        await flushPending()
        let sent = !pending.contains(write)
        if sent { await refreshAfterChange() }
        return sent
    }

    func dropPendingHealth() {
        pending.removeAll { if case .health = $0 { true } else { false } }
    }

    /// A ride or strength log shows at once, before (or without) the backend's answer.
    func keepLocally(_ activity: Activity) {
        activities.removeAll { $0.id == activity.id }
        activities.append(activity)
        activities.sort { $0.startDate < $1.startDate }
        recompute()
        refreshProgression()
    }

    func forgetLocally(_ id: String) {
        activities.removeAll { $0.id == id }
        recompute()
        refreshProgression()
        persist()
    }

    func recompute() {
        estimate = CriticalPower.estimate(activities: activities, now: now())
        fittedFatigueDays = FatigueFit.fit(activities: activities, now: now())
        let start = activities.first?.startDate ?? now()
        fitnessSeries = FitnessModel.series(activities: activities, from: start, through: now(), fatigueDays: fatigueDays)
    }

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

    func persist() {
        store.save(LocalSnapshot(profile: profile, onboarded: onboarded, plan: onboarded ? plan : nil, revision: revision,
                                 activities: activities, customWorkouts: customWorkouts, today: todayAnswer, refreshedAt: refreshedAt,
                                 pending: pending))
    }

    /// Signed out: nothing of the rider's stays on screen.
    func forget() {
        profile = AthleteProfile()
        onboarded = false
        plan = TrainingPlan(anchor: Calendar.training.startOfWeek(for: now()), weeks: [])
        revision = 0
        activities = []
        takeCustomWorkouts([])
        todayAnswer = nil
        refreshedAt = nil
        pending = []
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
