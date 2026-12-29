import Foundation

/// Fitness, fatigue and form carried forward from today through the planned weeks, as if the plan is ridden as written.
public enum FitnessForecast {
  /// Projected days from today through the plan's last day. Today folds in its still-planned sessions on top of what's
  /// already ridden, so with nothing left today the first point is `today` itself.
  public static func project(
    from today: FitnessPoint, plan: TrainingPlan, through end: Date? = nil,
    fatigueDays: Double = FitnessModel.fatigueDays, calendar: Calendar = .training
  ) -> [FitnessPoint] {
    let first = calendar.startOfDay(for: today.date)
    guard let last = end.map({ calendar.startOfDay(for: $0) }) ?? lastPlannedDay(plan, calendar: calendar), last > first else {
      return []
    }
    let load = plannedLoad(plan, from: first, calendar: calendar)
    var points: [FitnessPoint] = []
    var fitness = today.fitness
    var fatigue = today.fatigue
    if let remaining = load[first], remaining > 0 {
      // Undo today's step to re-run it with the planned load added.
      let fitnessBefore = (today.fitness * FitnessModel.fitnessDays - today.tss) / (FitnessModel.fitnessDays - 1)
      let fatigueBefore = (today.fatigue * fatigueDays - today.tss) / (fatigueDays - 1)
      let tss = today.tss + remaining
      fitness = fitnessBefore + (tss - fitnessBefore) / FitnessModel.fitnessDays
      fatigue = fatigueBefore + (tss - fatigueBefore) / fatigueDays
      points.append(FitnessPoint(date: first, tss: tss, fitness: fitness, fatigue: fatigue, form: today.form))
    } else {
      points.append(today)
    }
    var day = first
    while let next = calendar.date(byAdding: .day, value: 1, to: day), next <= last {
      day = next
      let tss = load[day] ?? 0
      let form = fitness - fatigue
      fitness += (tss - fitness) / FitnessModel.fitnessDays
      fatigue += (tss - fatigue) / fatigueDays
      points.append(FitnessPoint(date: day, tss: tss, fitness: fitness, fatigue: fatigue, form: form))
    }
    return points
  }

  /// Planned TSS per day from `start`: sessions still to do (rides and strength alike); skipped and missed count nothing.
  static func plannedLoad(_ plan: TrainingPlan, from start: Date, calendar: Calendar) -> [Date: Double] {
    var load: [Date: Double] = [:]
    for session in plan.weeks.flatMap(\.sessions) where session.status == .planned && session.activityID == nil {
      let day = calendar.startOfDay(for: session.date)
      if day >= start { load[day, default: 0] += session.plannedTSS }
    }
    return load
  }

  static func lastPlannedDay(_ plan: TrainingPlan, calendar: Calendar) -> Date? {
    plan.weeks.map(\.start).max().flatMap { calendar.date(byAdding: .day, value: 6, to: calendar.startOfDay(for: $0)) }
  }
}
