import Foundation

/// Bluetooth Fitness Machine Service (FTMS) and friends: UUIDs, parsers and control-point commands.
public enum FTMS {
  public static let service = "1826"
  public static let indoorBikeData = "2AD2"
  public static let controlPoint = "2AD9"
  public static let machineStatus = "2ADA"
  public static let heartRateService = "180D"
  public static let heartRateMeasurement = "2A37"
  public static let cyclingPowerService = "1818"
  public static let cyclingPowerMeasurement = "2A63"

  public struct BikeData: Equatable, Sendable {
    public var speedKph: Double?
    public var cadence: Double?
    public var power: Double?
    public var heartRate: Double?
  }

  /// Parses Indoor Bike Data (0x2AD2). Fields appear in spec order when their flag is set (bit 0 inverted: speed).
  public static func parseBikeData(_ data: Data) -> BikeData? {
    let bytes = [UInt8](data)
    guard bytes.count >= 2 else { return nil }
    let flags = UInt16(bytes[0]) | UInt16(bytes[1]) << 8
    var offset = 2
    var result = BikeData()
    func u16() -> UInt16? {
      guard offset + 2 <= bytes.count else { return nil }
      defer { offset += 2 }
      return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }
    func skip(_ n: Int) { offset += n }
    if flags & 0x0001 == 0 { result.speedKph = u16().map { Double($0) / 100 } }
    if flags & 0x0002 != 0 { skip(2) }        // average speed
    if flags & 0x0004 != 0 { result.cadence = u16().map { Double($0) / 2 } }
    if flags & 0x0008 != 0 { skip(2) }        // average cadence
    if flags & 0x0010 != 0 { skip(3) }        // total distance
    if flags & 0x0020 != 0 { skip(2) }        // resistance level
    if flags & 0x0040 != 0 { result.power = u16().map { Double(Int16(bitPattern: $0)) } }
    if flags & 0x0080 != 0 { skip(2) }        // average power
    if flags & 0x0100 != 0 { skip(5) }        // expended energy
    if flags & 0x0200 != 0, offset < bytes.count { result.heartRate = Double(bytes[offset]); offset += 1 }
    return result
  }

  /// Heart Rate Measurement (0x2A37): 8- or 16-bit value by flag bit 0.
  public static func parseHeartRate(_ data: Data) -> Double? {
    let bytes = [UInt8](data)
    guard bytes.count >= 2 else { return nil }
    if bytes[0] & 0x01 == 0 { return Double(bytes[1]) }
    guard bytes.count >= 3 else { return nil }
    return Double(UInt16(bytes[1]) | UInt16(bytes[2]) << 8)
  }

  /// Cycling Power Measurement (0x2A63): instantaneous power follows the 16-bit flags.
  public static func parseCyclingPower(_ data: Data) -> Double? {
    let bytes = [UInt8](data)
    guard bytes.count >= 4 else { return nil }
    return Double(Int16(bitPattern: UInt16(bytes[2]) | UInt16(bytes[3]) << 8))
  }

  public enum Command: Equatable, Sendable {
    case requestControl, reset, start, stop, pause
    case targetPower(Int)
    /// Indoor bike simulation (0x11): wind m/s, grade as a fraction, Crr, wind resistance coefficient kg/m.
    case simulation(windSpeed: Double, grade: Double, crr: Double, windResistance: Double)

    public var data: Data {
      switch self {
      case .requestControl: return Data([0x00])
      case .reset: return Data([0x01])
      case .start: return Data([0x07])
      case .stop: return Data([0x08, 0x01])
      case .pause: return Data([0x08, 0x02])
      case .targetPower(let watts):
        let value = UInt16(bitPattern: Int16(clamping: max(0, min(watts, 2000))))
        return Data([0x05, UInt8(value & 0xFF), UInt8(value >> 8)])
      case .simulation(let wind, let grade, let crr, let cw):
        // Wind in 0.001 m/s, grade in 0.01 %, Crr in 0.0001, Cw in 0.01 kg/m (FTMS 4.16.2.18).
        let windValue = UInt16(bitPattern: Int16(clamping: Int((wind * 1000).rounded())))
        let gradeValue = UInt16(bitPattern: Int16(clamping: Int((grade * 10000).rounded())))
        let crrValue = UInt8(clamping: Int((crr * 10000).rounded()))
        let cwValue = UInt8(clamping: Int((cw * 100).rounded()))
        return Data([0x11, UInt8(windValue & 0xFF), UInt8(windValue >> 8), UInt8(gradeValue & 0xFF),
                     UInt8(gradeValue >> 8), crrValue, cwValue])
      }
    }
  }

  /// Control point indication: 0x80, the request op code, a result (0x01 is success).
  public static func parseResponse(_ data: Data) -> (opCode: UInt8, success: Bool)? {
    let bytes = [UInt8](data)
    guard bytes.count >= 3, bytes[0] == 0x80 else { return nil }
    return (bytes[1], bytes[2] == 0x01)
  }
}
