import Foundation

/// Where an event's furniture stands along its route: the arch over the start and the finish (one arch where a loop race
/// starts and finishes in the same place), each over its painted line, and a race's pen behind the start. Zephyr World
/// builds it in 3D; the flat ride view draws it on the map and the profile.
nonisolated public struct EventCourseLayout: Hashable, Sendable {
  public enum Arch: UInt8, Hashable, Sendable {
    case start, finish, startFinish

    public var title: String {
      switch self {
      case .start: "Start"
      case .finish: "Finish"
      case .startFinish: "Start · Finish"
      }
    }
  }

  public struct Gate: Hashable, Sendable {
    public let arch: Arch
    public let metres: Double
  }

  public let gates: [Gate]
  /// A race's pen, metres along the route behind the start: the field's rows plus some slack.
  public let pen: ClosedRange<Double>?

  /// A finish this close to the start, round a loop, shares its arch.
  public static let sharedArchM = 25.0
  public static let penSlackM = 6.0

  public init(run: EventRun, route: Route, riders: Int) {
    let lap = route.lengthM
    let apart = lap > 0 && route.isLoop ? abs(remainder(run.finishM - run.startM, lap)) : abs(run.finishM - run.startM)
    gates = apart < Self.sharedArchM
      ? [Gate(arch: .startFinish, metres: run.finishM)]
      : [Gate(arch: .start, metres: run.startM), Gate(arch: .finish, metres: run.finishM)]
    let depth = Double(riders / 3 + 1) * GroupRide.penRowM + Self.penSlackM
    pen = run.isRace ? (run.startM - depth)...run.startM : nil
  }
}
