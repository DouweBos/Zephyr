// Domain/TrainingStore.swift
// Zephyr
//
// The rider's profile, plan, history, progress and achievements as the backend last answered, cached so Zephyr opens and
// rides offline. Every plan change is asked of the backend; refreshes fetch only what its changes cursor says is stale.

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
    /// What the planner allows on each planned session from today on, by session id, as the plan's answer said.
    private(set) var planActions: [String: SessionActions] = [:]
    private(set) var activities: [Activity]
    /// The rider's own workouts from the builder, newest first.
    private(set) var customWorkouts: [CustomWorkout] = []
    /// Today's planning advice from the engine: readiness's offers, weather swaps, the block's next landmark.
    private(set) var todayAnswer: TodayAnswer?
    /// What the last replan said it changed, shown once on Today.
    private(set) var lastChanges: [String] = []
    /// The day the rider turned down a longer ride, so it isn't offered again that day.
    var dismissedAddedLoadDay: String?
    /// Fitness, power, eFTP, load and totals as the backend's engine last computed them.
    private(set) var progress: ProgressAnswer?
    /// Zephyr Ride's calendar by local day, today's and tomorrow's as the server last answered.
    private(set) var eventDays: [String: EventsAnswer] = [:]
    /// XP, level, achievements and badges as the backend last answered.
    private(set) var progression = Progression.empty
    /// Each exercise's last sets and the next targets, as the backend last answered.
    private(set) var strengthProgress: StrengthAnswer?
    /// What each ride uploaded this launch earned, as the backend answered its upload.
    private(set) var rideProgress: [String: ProgressMoment] = [:]
    /// When the backend last answered; nil before it ever has.
    private(set) var refreshedAt: Date?
    /// The last ask failed for want of a connection: the screens say their plan is as of `refreshedAt`.
    private(set) var isOffline = false
    private(set) var isRefreshing = false
    /// A plan change is on its way to the backend.
    private(set) var isAsking = false
    @ObservationIgnored private(set) var pending: [PendingWrite]
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    /// The flush sending `pending` now, if one is.
    @ObservationIgnored private var flushing: Task<Void, Never>?
    /// Settings typed in a form: shown at once, sent once the typing stops.
    @ObservationIgnored private var profileEdit: Task<Void, Never>?
    /// The profile as the backend last answered it; settings ops send what differs from it.
    @ObservationIgnored private(set) var answeredProfile: AthleteProfile
    /// The backend's changes cursor as of the last refresh; nil until one has loaded everything.
    @ObservationIgnored private(set) var changesCursor: Int?
    @ObservationIgnored private var loadsIssued = 0
    /// The newest load whose answer each part holds.
    @ObservationIgnored private var landedTickets: [Int: Int] = [:]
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
        planActions = snapshot.actions ?? [:]
        customWorkouts = snapshot.customWorkouts
        todayAnswer = snapshot.today
        refreshedAt = snapshot.refreshedAt
        pending = snapshot.pending
        progress = snapshot.progress
        progression = snapshot.progression ?? .empty
        strengthProgress = snapshot.strength
        changesCursor = snapshot.changesCursor
        eventDays = snapshot.events ?? [:]
        WorkoutLibrary.register(snapshot.customWorkouts)
        plan = snapshot.plan ?? TrainingPlan(anchor: Calendar.training.startOfWeek(for: now()), weeks: [])
    }

    // MARK: - Derived

    /// The FTP everything is scaled to, as the backend last answered it; the rider's own number before it ever has.
    var ftp: Double {
        if let override = profile.ftpOverride, override > 0 { return override }
        return todayAnswer?.ftp ?? progress?.ftp ?? 0
    }

    var estimate: CriticalPowerEstimate { progress?.estimate ?? .none }
    var fitnessSeries: [FitnessPoint] { progress?.fitness ?? [] }
    var today: FitnessPoint? { fitnessSeries.last }
    /// Fitness carried through the planned weeks, as of the backend's last answer.
    var fitnessForecast: [FitnessPoint] { progress?.forecast ?? [] }
    /// Fitted from a year of the rider's rides; nil until there's a year, or when the default fits as well.
    var fittedFatigueDays: Double? { progress?.fittedFatigueDays }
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
    /// What the planner allows on a session; nil for one it allows nothing on (done, skipped, gone by).
    func actions(for session: PlannedSession) -> SessionActions? { planActions[session.id] }
    func activity(id: String?) -> Activity? { id.flatMap { id in activities.first { $0.id == id } } }
    func week(containing session: PlannedSession) -> TrainingWeek? { plan.week(containing: session.date) }

    var powerCurve90: [Int: Double] { progress?.powerCurve90 ?? [:] }
    var powerCurveAllTime: [Int: Double] { progress?.powerCurveAllTime ?? [:] }

    /// FTP in about four weeks if the plan is ridden: shown beside the estimate, never used for zones or the planner.
    var ftpPrediction: FTPPrediction? { progress?.prediction }

    /// Weekly eFTP, oldest first, up to a year.
    func ftpHistory(weeks: Int = 16) -> [(Date, Double)] {
        (progress?.ftpHistory ?? []).suffix(weeks).map { ($0.date, $0.eftp) }
    }

    /// Done and planned load per week, for the weekly load chart.
    func weeklyLoad() -> [WeeklyLoad] {
        (progress?.weeklyLoad ?? []).compactMap { week in
            ISO8601.parseDay(week.start).map { WeeklyLoad(start: $0, done: week.tss, planned: week.plannedTSS) }
        }
    }

    /// The rider's own setting, else the constant fitted from their year, else the conventional 7 days.
    var fatigueDays: Double {
        if profile.fatigueDays != nil { return profile.fatigueTimeConstant }
        return progress?.fatigueDays ?? FitnessModel.fatigueDays
    }

    /// Whether the Garage's choice is unlocked, as the server's progression says.
    func isUnlocked(_ item: GarageItem) -> Bool { progression.garage.isUnlocked(item) }
    func dismissChanges() { lastChanges = [] }

    // MARK: - Asking the backend

    /// Sends what waited for a connection, then takes what the changes cursor says is stale, and Today. One asked for
    /// while one runs waits for it and one more pass, since the running one asked what changed before the caller's change.
    func refresh() async {
        guard api != nil, canAsk() else { return }
        if let refreshing {
            refreshAgain = true
            return await refreshing.value
        }
        let pass = Task {
            isRefreshing = true
            repeat {
                refreshAgain = false
                await refreshOnce()
            } while refreshAgain && !isOffline
            isRefreshing = false
            refreshing = nil
        }
        refreshing = pass
        await pass.value
    }

    private func refreshOnce() async {
        guard let api else { return }
        await flushPending()
        do {
            let (parts, cursor) = try await staleParts(api)
            try await load(parts, from: api)
            changesCursor = cursor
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
            // Acting before the first refresh: ask against the backend's revision, not the empty cache's 0.
            if refreshedAt == nil { take(try await api.plan()) }
            switch try await api.planOp(op, baseRevision: revision) {
            case .applied(let applied):
                take(applied.plan)
                // A settings change shows at once; the profile the backend answers next confirms it, and loads asked
                // before it (a refresh it crossed) answer a profile without it, so they no longer land.
                if case .settings(let fields) = op, let applied = try? profile.applying(fields) {
                    profile = applied
                    landedTickets[StaleParts.profile.rawValue] = issueLoadTicket()
                }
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
    static let needsConnectionTitle = "Needs a connection to change your plan"

    /// Whether planner actions can be asked now; offline or signed out they show disabled with `needsConnection`.
    var canPlan: Bool { api != nil && canAsk() && !isOffline }

    /// After a change the profile (a settings op), the history (a rescore), progress and Today's advice may differ too.
    private func refreshAfterChange() async {
        defer { onChange?() }
        guard let api else { return }
        try? await load([.profile, .activities, .progress], from: api)
        answered()
    }

    private func answered() {
        isOffline = false
        refreshedAt = now()
        persist()
    }

    private func failed(_ error: Error) {
        let offline = error is URLError
        isOffline = offline
        if case APIError.refused(let reason) = error {
            lastRefusal = reason
        } else {
            lastRefusal = offline ? Self.needsConnection : "Couldn't reach Zephyr: \(error.localizedDescription)"
        }
        onNotice?(lastRefusal ?? "")
    }

    func take(_ answer: ProfileAnswer) {
        profile = answer.profile
        answeredProfile = answer.profile
        onboarded = answer.onboarded
    }

    func issueLoadTicket() -> Int {
        loadsIssued += 1
        return loadsIssued
    }

    /// Whether a load's answer for `part` is newer than the one shown; if so it's now the one shown.
    func landed(_ part: StaleParts, _ ticket: Int) -> Bool {
        guard ticket > landedTickets[part.rawValue, default: 0] else { return false }
        landedTickets[part.rawValue] = ticket
        return true
    }

    func take(_ answer: PlanAnswer) {
        // An answer older than an op's own (a refresh that crossed it) never rolls the plan back.
        guard answer.revision >= revision || !onboarded else { return }
        revision = answer.revision
        if let plan = answer.plan { self.plan = plan }
        planActions = answer.actions ?? [:]
    }

    /// The backend's history without streams: rides kept here keep theirs.
    func takeActivities(_ list: [Activity]) {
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

    func takeCustomWorkouts(_ workouts: [CustomWorkout]) {
        customWorkouts.filter { old in !workouts.contains { $0.id == old.id } }.forEach { WorkoutLibrary.unregister(id: $0.id) }
        customWorkouts = workouts.sorted { $0.updatedAt > $1.updatedAt }
        WorkoutLibrary.register(workouts)
    }

    /// Writes that waited for a connection, in order; one that fails stays for next time, with the ones after it. One
    /// flush at a time: a caller arriving mid-flush waits for it, and the running loop picks up writes added meanwhile.
    private func flushPending() async {
        if let flushing { return await flushing.value }
        let flush = Task {
            await sendPending()
            flushing = nil
        }
        flushing = flush
        await flush.value
    }

    private func sendPending() async {
        guard let api else { return }
        while let write = pending.first {
            do {
                let answer = try await Self.put(write, to: api)
                // Dropped meanwhile (signed out, Health turned off): its answer is no longer wanted.
                guard removePending(write) else { continue }
                if let answer { take(answer, for: write) }
                persist()
            } catch let error as APIError {
                // The backend refused it: sending it again won't change that.
                removePending(write)
                persist()
                onNotice?(error.localizedDescription)
            } catch {
                isOffline = error is URLError
                return
            }
        }
    }

    private static func put(_ write: PendingWrite, to api: ZephyrAPI) async throws -> ReplanAnswer? {
        switch write {
        case .activity(let ride): return try await api.putActivity(ride)
        case .strength(let log, let session): return try await api.putStrength(log, sessionID: session)
        case .checkIn(let day, let feeling, let soreness): return try await api.checkIn(on: day, feeling: feeling, soreness: soreness)
        case .health(let days): try await api.putHealthDays(days); return nil
        case .clearHealth: try await api.deleteHealthDays(); return nil
        }
    }

    /// Removes the write sent, wherever it now is; false when it's already gone.
    @discardableResult
    private func removePending(_ write: PendingWrite) -> Bool {
        guard let index = pending.firstIndex(of: write) else { return false }
        pending.remove(at: index)
        return true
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

    /// A write's answer: the replanned plan and its messages, and for a ride the backend's verdict, which replaces the
    /// ride's provisional one (the streams recorded here stay).
    private func take(_ answer: ReplanAnswer, for write: PendingWrite) {
        if let plan = answer.plan { take(plan) }
        if !answer.messages.isEmpty { lastChanges = answer.messages }
        guard case .activity(let ride) = write else { return }
        let id = ride.id
        if let progress = answer.progress { rideProgress[id] = progress }
        guard var judged = answer.activity, judged.id == id else { return }
        judged.streams = activities.first { $0.id == id }?.streams ?? judged.streams
        keepLocally(judged)
    }

    /// A ride or strength log shows at once, before (or without) the backend's answer.
    func keepLocally(_ activity: Activity) {
        activities.removeAll { $0.id == activity.id }
        activities.append(activity)
        activities.sort { $0.startDate < $1.startDate }
    }

    func forgetLocally(_ id: String) {
        activities.removeAll { $0.id == id }
        persist()
    }

    func take(_ answer: ProgressAnswer) { progress = answer }
    func take(_ answer: Progression) { progression = answer }
    func take(_ answer: StrengthAnswer) { strengthProgress = answer }
    func take(_ answer: TodayAnswer) { todayAnswer = answer }

    /// Keeps the days answered and drops those before today.
    func takeEventDays(_ answers: [EventsAnswer]) {
        let today = ISO8601.day(now())
        var days = eventDays.filter { $0.key >= today }
        for answer in answers { days[answer.day] = answer }
        eventDays = days
    }

    func persist() {
        store.save(LocalSnapshot(profile: profile, onboarded: onboarded, plan: onboarded ? plan : nil, revision: revision,
                                 actions: planActions, activities: activities, customWorkouts: customWorkouts, today: todayAnswer,
                                 refreshedAt: refreshedAt,
                                 pending: pending, progress: progress, progression: progression, changesCursor: changesCursor,
                                 events: eventDays, strength: strengthProgress))
    }

    /// Signed out: nothing of the rider's stays on screen.
    func forget() {
        profile = AthleteProfile()
        onboarded = false
        plan = TrainingPlan(anchor: Calendar.training.startOfWeek(for: now()), weeks: [])
        revision = 0
        planActions = [:]
        activities = []
        takeCustomWorkouts([])
        todayAnswer = nil
        refreshedAt = nil
        pending = []
        progress = nil
        progression = .empty
        strengthProgress = nil
        changesCursor = nil
        eventDays = [:]
        persist()
    }
}

struct WeeklyLoad: Identifiable, Hashable {
    let start: Date
    let done: Double
    let planned: Double
    var id: Date { start }
}
