import Foundation

/// The rider's own session-RPE to TSS mapping, fitted from rides rated and measured with power: TSS per hour =
/// 100 × scale × (RPE / 10)^exponent. Session RPE tracks measured load within a person but on their own scale [E1] [E8],
/// so the conventional squared mapping is replaced once there are enough rides to fit theirs.
public struct RPECalibration: Codable, Hashable, Sendable {
  public var scale: Double
  public var exponent: Double
  /// Rides the fit came from.
  public var rides: Int

  public init(scale: Double = 1, exponent: Double = 2, rides: Int = 0) {
    self.scale = scale
    self.exponent = exponent
    self.rides = rides
  }

  /// Before calibration: an hour at RPE 10 equals an hour at FTP.
  public static let conventional = RPECalibration()

  public static let ridesNeeded = 20
  static let minimumMinutes = 20
  static let scaleRange = 0.5...1.5
  static let exponentRange = 1.0...3.0
  /// Below this spread of ln(RPE) the exponent can't be told apart, so only the scale is fitted.
  static let minimumSpread = 0.01

  public func tssPerHour(rpe: Double) -> Double {
    100 * scale * pow(min(max(rpe, 1), 10) / 10, exponent)
  }

  /// Rides that count towards the fit: rated, with power and 20 minutes or more.
  public static func ratedRides(_ activities: [Activity]) -> Int {
    activities.filter { point($0) != nil }.count
  }

  /// From rides with a session RPE and a power-based TSS of 20 minutes or more; nil until there are 20.
  public static func fit(activities: [Activity]) -> RPECalibration? {
    let points = activities.compactMap(point)
    guard points.count >= ridesNeeded else { return nil }
    let n = Double(points.count)
    let meanX = points.reduce(0) { $0 + $1.x } / n, meanY = points.reduce(0) { $0 + $1.y } / n
    let spread = points.reduce(0) { $0 + pow($1.x - meanX, 2) } / n
    let covariance = points.reduce(0) { $0 + ($1.x - meanX) * ($1.y - meanY) } / n
    let exponent = spread < minimumSpread ? 2 : min(max(covariance / spread, exponentRange.lowerBound), exponentRange.upperBound)
    let scale = exp(meanY - exponent * meanX)
    return RPECalibration(scale: min(max(scale, scaleRange.lowerBound), scaleRange.upperBound), exponent: exponent,
                          rides: points.count)
  }

  /// ln(RPE/10) against ln(TSS per hour / 100).
  private static func point(_ ride: Activity) -> (x: Double, y: Double)? {
    guard ride.sport.isRide, ride.hasPower, let rpe = ride.sessionRPE, let tss = ride.tss, tss > 0 else { return nil }
    let seconds = ride.movingSec ?? ride.durationSec
    guard seconds >= minimumMinutes * 60 else { return nil }
    return (log(min(max(rpe, 1), 10) / 10), log(tss / (Double(seconds) / 3600) / 100))
  }
}
