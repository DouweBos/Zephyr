import Foundation

/// A button on a hardware shifter: a game controller, a Bluetooth remote, or a Zwift Click or Play mapped onto the same
/// names (spec/components/hardware-shifters.md).
nonisolated public enum ControllerButton: String, Codable, CaseIterable, Hashable, Sendable {
  case rightShoulder, leftShoulder, rightTrigger, leftTrigger
  case a, b, x, y
  case dpadUp, dpadDown, dpadLeft, dpadRight
  case menu

  public var title: String {
    switch self {
    case .rightShoulder: "Right shoulder"
    case .leftShoulder: "Left shoulder"
    case .rightTrigger: "Right trigger"
    case .leftTrigger: "Left trigger"
    case .a: "A"
    case .b: "B"
    case .x: "X"
    case .y: "Y"
    case .dpadUp: "D-pad up"
    case .dpadDown: "D-pad down"
    case .dpadLeft: "D-pad left"
    case .dpadRight: "D-pad right"
    case .menu: "Menu"
    }
  }
}

/// What a shifter button does in a ride.
nonisolated public enum ShifterAction: String, Codable, CaseIterable, Hashable, Sendable {
  case shiftUp, shiftDown, lap, skipInterval, pause, camera

  public var title: String {
    switch self {
    case .shiftUp: "Shift up"
    case .shiftDown: "Shift down"
    case .lap: "Lap"
    case .skipInterval: "Skip interval"
    case .pause: "Pause"
    case .camera: "Change camera"
    }
  }

  /// The ride command it sends, the same one the iPhone companion sends.
  public var command: RideRemoteCommand {
    switch self {
    case .shiftUp: .shift(up: true)
    case .shiftDown: .shift(up: false)
    case .lap: .lap
    case .skipInterval: .skipInterval
    case .pause: .togglePause
    case .camera: .cycleCamera
    }
  }
}

/// Which button does what. A button does one thing; an action may have several buttons (the shoulders and the d-pad
/// both shift, so a remote with only a d-pad shifts too).
nonisolated public struct ShifterBindings: Codable, Hashable, Sendable {
  public private(set) var actions: [ControllerButton: ShifterAction]

  public init(_ actions: [ControllerButton: ShifterAction]) {
    self.actions = actions
  }

  /// Shoulders and triggers shift, as Zwift's controllers do (right harder); the d-pad shifts for remotes with only a
  /// d-pad, and B shifts down so one Zwift Play side shifts both ways; A marks a lap, Y skips the interval, X changes
  /// the camera, Menu pauses.
  public static let standard = ShifterBindings([
    .rightShoulder: .shiftUp, .leftShoulder: .shiftDown, .rightTrigger: .shiftUp, .leftTrigger: .shiftDown,
    .dpadUp: .shiftUp, .dpadDown: .shiftDown, .b: .shiftDown, .a: .lap, .y: .skipInterval, .x: .camera, .menu: .pause
  ])

  public func action(for button: ControllerButton) -> ShifterAction? { actions[button] }

  /// The action's first button, in the order buttons are listed, for a setting showing one.
  public func button(for action: ShifterAction) -> ControllerButton? {
    ControllerButton.allCases.first { actions[$0] == action }
  }

  /// The action on this button alone: its other buttons let go of it, and the button leaves whatever it did before.
  /// Nil clears the action from every button.
  public mutating func bind(_ action: ShifterAction, to button: ControllerButton?) {
    actions = actions.filter { $0.value != action }
    if let button { actions[button] = action }
  }
}

/// Edge detection for a controller that reports what's held: each button acts once, when it goes down.
nonisolated public struct ButtonPresses: Hashable, Sendable {
  private var held: Set<ControllerButton> = []

  public init() {}

  /// The buttons that went down since the last report.
  public mutating func update(held now: Set<ControllerButton>) -> [ControllerButton] {
    defer { held = now }
    return ControllerButton.allCases.filter { now.contains($0) && !held.contains($0) }
  }
}
