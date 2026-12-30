import Foundation

/// What earns each achievement, read from activities and the plan alone. None rewards riding more days in a row or
/// harder than planned.
public enum AchievementRules {
  /// Kept days in a row that earn a consistency badge; rest days count.
  public static let streakLengths = [7, 14, 30, 60, 100]
  /// Share of a block's sessions done for it to count as completed.
  public static let blockShare = 0.8
  /// Interval compliance for the first VO2max session badge.
  public static let vo2Compliance = 0.95
  /// Recovery rides at no more than this share of their planned load, and how many earn the badge.
  public static let easyLoadShare = 1.2
  public static let easyRides = 5
  public static let everestM = 8848.0
  /// Zephyr Ride events of any kind for the Regular badge.
  public static let regularEvents = 10

  /// The planned session each activity completed, and the plan around it.
  public struct Context {
    public let activities: [Activity]
    public let plan: TrainingPlan
    public let session: (Activity) -> PlannedSession?
    public let streakDays: [PlanStreak.Day]
    public let now: Date
    public let calendar: Calendar
  }

  public static func evaluate(_ context: Context, world: ProgressionWorld, routeBadges: [RouteBadge]) -> [Achievement] {
    training(context) + consistency(context) + challenges(context, world: world, routeBadges: routeBadges) + events(context)
  }

  // MARK: - Events

  /// Races finished and placed, points jerseys, and events ridden with the field; the result, not the effort, earns them.
  static func events(_ c: Context) -> [Achievement] {
    let ridden = c.activities.filter { $0.eventResult != nil }.sorted { $0.startDate < $1.startDate }
    let races = ridden.filter { $0.eventResult?.kind == .race && $0.eventResult?.place != nil }
    func dates(_ include: (EventResult) -> Bool) -> [Date] {
      races.filter { $0.eventResult.map(include) ?? false }.map(\.startDate)
    }
    let regular = ridden.count >= regularEvents ? [ridden[regularEvents - 1].startDate] : []
    return [
      Achievement(id: "first-race", title: "First race", detail: "Finish a race in Zephyr Ride.", symbol: "flag.2.crossed.fill",
                  group: .events, earned: races.first.map { [$0.startDate] } ?? []),
      Achievement(id: "podium", title: "On the podium", detail: "Finish a race in the top three, overall or in your category.",
                  symbol: "medal.fill", group: .events, earned: dates { ($0.bestPlace ?? .max) <= 3 }),
      Achievement(id: "race-win", title: "Race winner", detail: "Win a race, overall or your category.", symbol: "trophy.fill",
                  group: .events, earned: dates { $0.bestPlace == 1 }),
      Achievement(id: "points-jersey", title: "Points jersey",
                  detail: "Finish a race with the most sprint or KOM points in the field.", symbol: "tshirt.fill", group: .events,
                  earned: dates { !($0.jerseys ?? []).isEmpty }),
      Achievement(id: "regular", title: "Regular", detail: "Ride \(regularEvents) events: races, group rides or group workouts.",
                  symbol: "person.3.fill", group: .events, earned: regular,
                  progress: min(1, Double(ridden.count) / Double(regularEvents)),
                  progressLabel: "\(min(ridden.count, regularEvents)) of \(regularEvents)"),
    ]
  }

  // MARK: - Training

  static func training(_ c: Context) -> [Achievement] {
    let matched = c.activities.compactMap { a in c.session(a).map { (activity: a, session: $0) } }
    let firstSession = matched.map(\.activity.startDate).min()
    let vo2 = matched.filter { pair in
      template(pair.session)?.category == .vo2max && (pair.activity.compliance?.score ?? 0) >= vo2Compliance
    }.map(\.activity.startDate).min()
    let easy = matched.filter { pair in
      guard template(pair.session)?.category == .recovery, pair.session.plannedTSS > 0 else { return false }
      return (pair.activity.sessionTSS ?? pair.activity.tss ?? 0) / pair.session.plannedTSS <= easyLoadShare
    }.map(\.activity.startDate).sorted()
    let ftpRises = ftpRises(c.activities, session: c.session)
    return [
      Achievement(id: "first-session", title: "First session", detail: "Complete your first planned session.",
                  symbol: "flag.checkered", group: .training, earned: firstSession.map { [$0] } ?? []),
      Achievement(id: "easy-means-easy", title: "Easy means easy",
                  detail: "Ride \(easyRides) recovery sessions no harder than planned.", symbol: "leaf.fill", group: .training,
                  earned: easy.count >= easyRides ? [easy[easyRides - 1]] : [],
                  progress: min(1, Double(easy.count) / Double(easyRides)), progressLabel: "\(min(easy.count, easyRides)) of \(easyRides)"),
      Achievement(id: "vo2-nailed", title: "VO2max, nailed", detail: "Ride a VO2max session with 95% or better interval compliance.",
                  symbol: "lungs.fill", group: .training, earned: vo2.map { [$0] } ?? []),
      Achievement(id: "ftp-up", title: "FTP up",
                  detail: "Raise your FTP with a fitness test, planned or from the Library, beyond test-to-test noise.",
                  symbol: "chart.line.uptrend.xyaxis", group: .training, earned: ftpRises),
    ]
  }

  static func template(_ session: PlannedSession) -> WorkoutTemplate? {
    session.kind.isRide ? WorkoutLibrary.template(id: session.kind.templateID) : nil
  }

  /// Tests, planned or ridden from the Library, whose FTP rose past the estimate from the 90 days of riding before them
  /// by more than test noise.
  static func ftpRises(_ all: [Activity], session: (Activity) -> PlannedSession?) -> [Date] {
    all.compactMap { activity in
      let ridden = session(activity).flatMap(template) ?? activity.workoutID.flatMap { WorkoutLibrary.template(id: $0) }
      guard let test = ridden?.test, let curve = activity.meanMax, let ftp = test.ftp(curve: curve) else { return nil }
      let start = activity.startDate, since = start.addingTimeInterval(-90 * 86_400)
      let before = PowerCurve.merge(all.filter { $0.startDate >= since && $0.startDate < start }.compactMap(\.meanMax))
      let previous = CriticalPower.estimate(curve: before).eFTP
      return ftp > previous && FitnessTest.isRealChange(ftp, from: previous) ? start : nil
    }
  }

  // MARK: - Consistency

  static func consistency(_ c: Context) -> [Achievement] {
    return [perfectWeeks(c), blocks(c), streak(c)]
  }

  /// One badge with tiers: earned once for each length a run of kept days first reached.
  static func streak(_ c: Context) -> Achievement {
    let best = PlanStreak.best(c.streakDays, calendar: c.calendar)
    let reached = streakLengths.compactMap { PlanStreak.milestones(c.streakDays, length: $0, calendar: c.calendar).first }
    let tier = streakLengths.prefix(reached.count).last
    let next = streakLengths.first { $0 > best }
    return Achievement(
      id: "streak", title: "\(tier ?? streakLengths[0]) days on plan",
      detail: "Keep the plan days in a row: every session done, every rest day rested. Tiers at "
        + streakLengths.map(String.init).joined(separator: ", ") + " days.",
      symbol: "calendar.badge.checkmark", group: .consistency, earned: reached,
      progress: next.map { min(1, Double(best) / Double($0)) }, progressLabel: next.map { "Best \(best), next tier \($0)" })
  }

  /// Weeks over with every session done and no ride far harder than planned.
  static func perfectWeeks(_ c: Context) -> Achievement {
    let today = c.calendar.startOfDay(for: c.now)
    let byID = Dictionary(c.activities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let weeks = c.plan.weeks.filter { week in
      guard let end = c.calendar.date(byAdding: .day, value: 7, to: week.start), end <= today else { return false }
      let sessions = week.sessions.filter { $0.status != .skipped }
      return !sessions.isEmpty && sessions.allSatisfy { session in
        guard session.status == .completed else { return false }
        guard session.kind.isRide, let activity = session.activityID.flatMap({ byID[$0] }) else { return true }
        return SessionReview.verdict(activity, for: session) != .overdone
      }
    }
    return Achievement(id: "perfect-week", title: "Perfect week",
                       detail: "Finish a week with every planned session done, none ridden far harder than planned.",
                       symbol: "checkmark.seal.fill", group: .consistency,
                       earned: weeks.compactMap { c.calendar.date(byAdding: .day, value: 6, to: $0.start) })
  }

  /// Four-week blocks over with at least 80% of their sessions done.
  static func blocks(_ c: Context) -> Achievement {
    let today = c.calendar.startOfDay(for: c.now)
    let cycles = Dictionary(grouping: c.plan.weeks, by: \.cycle)
    let done = cycles.values.compactMap { weeks -> Date? in
      let sorted = weeks.sorted { $0.start < $1.start }
      guard sorted.count == TrainingPlan.cycleLength, sorted.first?.weekInCycle == 1, let last = sorted.last,
            let end = c.calendar.date(byAdding: .day, value: 7, to: last.start), end <= today else { return nil }
      let sessions = sorted.flatMap(\.sessions).filter { $0.status != .skipped }
      let completed = sessions.filter { $0.status == .completed }.count
      guard !sessions.isEmpty, Double(completed) / Double(sessions.count) >= blockShare else { return nil }
      return c.calendar.date(byAdding: .day, value: 6, to: last.start)
    }
    return Achievement(id: "block-complete", title: "Block complete",
                       detail: "Finish a four-week training block with at least 80% of its sessions done.",
                       symbol: "square.stack.3d.up.fill", group: .consistency, earned: done)
  }

  // MARK: - Challenges

  static func challenges(_ c: Context, world: ProgressionWorld, routeBadges: [RouteBadge]) -> [Achievement] {
    let rides = c.activities.filter(\.sport.isRide).sorted { $0.startDate < $1.startDate }
    var everest: [Date] = []
    var climbed = 0.0
    for ride in rides {
      climbed += ride.elevationM ?? 0
      while climbed >= everestM * Double(everest.count + 1) { everest.append(ride.startDate) }
    }
    let toward = climbed - everestM * Double(everest.count)
    var result = [Achievement(
      id: "everest", title: "Everest", detail: "Climb 8,848 m, the height of Everest, over all your rides.",
      symbol: "mountain.2.fill", group: .challenges, earned: everest, progress: toward / everestM,
      progressLabel: "\(Int(toward).formatted()) of \(Int(everestM).formatted()) m")]

    var firstEffort: [String: Date] = [:]
    for ride in rides {
      for effort in ride.segmentEfforts ?? [] where firstEffort[effort.segmentID] == nil {
        firstEffort[effort.segmentID] = ride.startDate.addingTimeInterval(effort.startSec)
      }
    }
    result += world.climbs.map { climb in
      Achievement(id: "summit-\(climb.segmentID)", title: climb.name, detail: "Ride \(climb.name) from its foot to the summit.",
                  symbol: "flag.fill", group: .challenges, earned: firstEffort[climb.segmentID].map { [$0] } ?? [])
    }
    let ridden = world.segmentIDs.compactMap { firstEffort[$0] }
    let allSegments = ridden.count == world.segmentIDs.count && !ridden.isEmpty
    result.append(Achievement(
      id: "segment-hunter", title: "Segment hunter", detail: "Set a personal record on every segment of Aeolia and its climbs.",
      symbol: "stopwatch.fill", group: .challenges, earned: allSegments ? [ridden.max()!] : [],
      progress: world.segmentIDs.isEmpty ? nil : Double(ridden.count) / Double(world.segmentIDs.count),
      progressLabel: "\(ridden.count) of \(world.segmentIDs.count)"))
    let loops = routeBadges.filter { !$0.isClassicClimb }
    let firsts = loops.compactMap(\.completions.first)
    result.append(Achievement(
      id: "all-of-aeolia", title: "All of Aeolia", detail: "Earn the badge of every route round the island.",
      symbol: "map.fill", group: .challenges, earned: firsts.count == loops.count && !loops.isEmpty ? [firsts.max()!] : [],
      progress: loops.isEmpty ? nil : Double(firsts.count) / Double(loops.count), progressLabel: "\(firsts.count) of \(loops.count)"))
    return result
  }
}
