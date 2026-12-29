import Foundation

/// Where FTP might be in about four weeks if the plan is ridden: a range, shown beside the estimate and never used for
/// zones or planning.
public struct FTPPrediction: Hashable, Sendable {
  public enum Basis: String, Sendable {
    /// How the rider's own eFTP has followed their fitness lately.
    case yourTrend
    /// Too little spread in recent fitness to read the rider's own response: a typical one.
    case typical
  }

  public let date: Date
  public let low: Double
  public let high: Double
  public let fitnessChange: Double
  public let basis: Basis
}

public enum FTPPredictor {
  public static let horizonDays = 28
  static let minimumHorizonDays = 14
  static let minimumEstimates = 6
  static let minimumHistoryDays = 42
  /// Fitness must have moved this much over the eFTP history before the rider's own response is read from it.
  static let minimumFitnessSpread = 8.0
  /// FTP change per fitness point, as a share of FTP.
  static let typicalResponse = 0.003
  static let responseRange = 0.001...0.006
  /// The range spans half to one and a half times the response, then the estimate's own error either side.
  static let responseSpread = (low: 0.5, high: 1.5)
  static let estimateError = 0.03

  /// nil without six weekly estimates, six weeks of fitness and two weeks of plan ahead.
  /// `tuning`, from a season of checked predictions, replaces the typical response and the estimate's error.
  public static func predict(
    currentFTP: Double, history: [(Date, Double)], fitness: [FitnessPoint], forecast: [FitnessPoint],
    tuning: FTPPredictionTuning? = nil, calendar: Calendar = .training
  ) -> FTPPrediction? {
    guard currentFTP > 0, history.count >= minimumEstimates, fitness.count >= minimumHistoryDays,
          let today = fitness.last, forecast.count > minimumHorizonDays else { return nil }
    let target = forecast[min(horizonDays, forecast.count - 1)]
    let change = target.fitness - today.fitness
    let (response, basis) = riderResponse(history: history, fitness: fitness, typical: tuning?.response ?? typicalResponse,
                                          calendar: calendar)
    let estimateError = tuning?.estimateError ?? estimateError
    let ends = [response * responseSpread.low * change, response * responseSpread.high * change]
    let low = currentFTP * (1 + (ends.min() ?? 0) - estimateError)
    let high = currentFTP * (1 + (ends.max() ?? 0) + estimateError)
    return FTPPrediction(date: target.date, low: low.rounded(), high: high.rounded(), fitnessChange: change, basis: basis)
  }

  /// The least-squares slope of weekly eFTP on that day's fitness, as a share of mean eFTP per fitness point.
  static func riderResponse(history: [(Date, Double)], fitness: [FitnessPoint], typical: Double = typicalResponse,
                            calendar: Calendar) -> (Double, FTPPrediction.Basis) {
    let byDay = Dictionary(fitness.map { (calendar.startOfDay(for: $0.date), $0.fitness) }, uniquingKeysWith: { $1 })
    let pairs = history.compactMap { date, watts in byDay[calendar.startOfDay(for: date)].map { ($0, watts) } }
    guard pairs.count >= minimumEstimates, let lo = pairs.map(\.0).min(), let hi = pairs.map(\.0).max(),
          hi - lo >= minimumFitnessSpread else { return (typical, .typical) }
    let count = Double(pairs.count)
    let meanX = pairs.reduce(0) { $0 + $1.0 } / count
    let meanY = pairs.reduce(0) { $0 + $1.1 } / count
    let covariance = pairs.reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
    let variance = pairs.reduce(0) { $0 + ($1.0 - meanX) * ($1.0 - meanX) }
    let slope = covariance / variance / meanY
    return (min(max(slope, responseRange.lowerBound), responseRange.upperBound), .yourTrend)
  }
}
