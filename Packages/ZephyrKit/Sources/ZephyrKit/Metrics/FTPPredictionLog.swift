import Foundation

/// One logged FTP prediction and, 28 days on, what the eFTP did.
public struct FTPPredictionRecord: Codable, Hashable, Sendable {
  /// `YYYY-MM-DD` it was made and the day it points to.
  public let made: String
  public let target: String
  /// The eFTP when it was made; the range is kept as changes against it, so a hand-set FTP doesn't skew the check.
  public let eFTP: Double
  public let lowChange: Double
  public let highChange: Double
  public let fitnessChange: Double
  /// The eFTP's change by the target day, once it's checked.
  public var actualChange: Double?

  public var isHit: Bool? { actualChange.map { (lowChange...highChange).contains($0) } }
}

/// What a season of checked predictions says about this rider: their response to fitness and how far off the range was.
public struct FTPPredictionTuning: Hashable, Sendable {
  public let response: Double
  public let estimateError: Double
  public let checked: Int
  /// Share of checked predictions whose range held the eFTP 28 days later.
  public let hitRate: Double
}

/// Logs a prediction a week and checks each against the eFTP when its day comes; once a season is checked, tunes the
/// typical response and the spread from them.
public enum FTPPredictionLog {
  static let everyDays = 7
  /// About a season of weekly predictions.
  public static let seasonChecks = 20
  static let errorRange = 0.02...0.08
  static let keptRecords = 104

  /// Adds today's prediction when the last one is a week old, and checks any whose day has come. Returns whether it changed.
  @discardableResult
  public static func update(_ records: inout [FTPPredictionRecord], prediction: FTPPrediction?, currentFTP: Double,
                            eFTP: Double, today: Date, calendar: Calendar = .training) -> Bool {
    let day = ISO8601.day(today, calendar: calendar)
    var changed = false
    for index in records.indices where records[index].actualChange == nil && records[index].target <= day && eFTP > 0 {
      records[index].actualChange = eFTP / records[index].eFTP - 1
      changed = true
    }
    let weekAgo = ISO8601.day(calendar.date(byAdding: .day, value: -everyDays, to: today) ?? today, calendar: calendar)
    let due = records.last.map { $0.made <= weekAgo } ?? true
    if due, let prediction, currentFTP > 0, eFTP > 0 {
      records.append(FTPPredictionRecord(
        made: day, target: ISO8601.day(prediction.date, calendar: calendar), eFTP: eFTP,
        lowChange: prediction.low / currentFTP - 1, highChange: prediction.high / currentFTP - 1,
        fitnessChange: prediction.fitnessChange))
      changed = true
    }
    if records.count > keptRecords { records.removeFirst(records.count - keptRecords) }
    return changed
  }

  /// nil until a season of predictions is checked. The response is the least-squares change per fitness point; the
  /// error the spread of what's left, both held inside the predictor's bounds.
  public static func tuning(_ records: [FTPPredictionRecord]) -> FTPPredictionTuning? {
    let checked = records.compactMap { record in record.actualChange.map { (record.fitnessChange, $0, record.isHit == true) } }
    guard checked.count >= seasonChecks else { return nil }
    let sxx = checked.reduce(0) { $0 + $1.0 * $1.0 }
    let sxy = checked.reduce(0) { $0 + $1.0 * $1.1 }
    let slope = sxx > 0 ? sxy / sxx : FTPPredictor.typicalResponse
    let response = min(max(slope, FTPPredictor.responseRange.lowerBound), FTPPredictor.responseRange.upperBound)
    let residual = (checked.reduce(0) { $0 + pow($1.1 - response * $1.0, 2) } / Double(checked.count)).squareRoot()
    let error = min(max(residual, errorRange.lowerBound), errorRange.upperBound)
    let hits = Double(checked.filter(\.2).count) / Double(checked.count)
    return FTPPredictionTuning(response: response, estimateError: error, checked: checked.count, hitRate: hits)
  }
}
