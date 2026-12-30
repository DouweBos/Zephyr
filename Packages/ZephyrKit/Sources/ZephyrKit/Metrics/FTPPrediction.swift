import Foundation

/// Where FTP might be in about four weeks if the plan is ridden: a range, shown beside the estimate and never used for
/// zones or planning.
public struct FTPPrediction: Codable, Hashable, Sendable {
  public enum Basis: String, Codable, Sendable {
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

/// One logged FTP prediction and, 28 days on, what the eFTP did; kept in the profile for the backend's tuning.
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
}
