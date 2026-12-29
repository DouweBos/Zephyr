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

/// A key on a remote that types (a camera shutter's volume-up, a page turner's arrows): a key by its HID keyboard
/// usage, or a media key.
nonisolated public enum ShifterKey: Codable, Hashable, Sendable {
  case key(Int)
  case media(MediaKey)

  public enum MediaKey: String, Codable, CaseIterable, Sendable {
    case volumeUp, volumeDown, playPause, next, previous
  }

  public var title: String {
    switch self {
    case .media(let key):
      switch key {
      case .volumeUp: "Volume up"
      case .volumeDown: "Volume down"
      case .playPause: "Play/pause"
      case .next: "Next track"
      case .previous: "Previous track"
      }
    case .key(let usage): Self.keyTitle(usage)
    }
  }

  /// HID keyboard page names (USB HID Usage Tables, page 0x07) for the keys remotes type.
  static func keyTitle(_ usage: Int) -> String {
    switch usage {
    case 0x04...0x1D: String(UnicodeScalar(UInt8(usage - 0x04 + 65)))
    case 0x1E...0x26: String(usage - 0x1D)
    case 0x27: "0"
    case 0x28: "Return"
    case 0x29: "Escape"
    case 0x2B: "Tab"
    case 0x2C: "Space"
    case 0x4B: "Page up"
    case 0x4E: "Page down"
    case 0x4F: "Right arrow"
    case 0x50: "Left arrow"
    case 0x51: "Down arrow"
    case 0x52: "Up arrow"
    case 0x80: "Volume up"
    case 0x81: "Volume down"
    default: "Key \(usage)"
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
  /// Keys from remotes that type, none by default: each does one action, beside whatever buttons do it.
  public private(set) var keys: [ShifterKey: ShifterAction]

  public init(_ actions: [ControllerButton: ShifterAction], keys: [ShifterKey: ShifterAction] = [:]) {
    self.actions = actions
    self.keys = keys
  }

  private enum CodingKeys: String, CodingKey { case actions, keys }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    actions = try c.decode([ControllerButton: ShifterAction].self, forKey: .actions)
    keys = try c.decodeIfPresent([ShifterKey: ShifterAction].self, forKey: .keys) ?? [:]
  }

  public func action(for key: ShifterKey) -> ShifterAction? { keys[key] }

  public func key(for action: ShifterAction) -> ShifterKey? {
    keys.filter { $0.value == action }.map(\.key).sorted { $0.title < $1.title }.first
  }

  /// The action on this key alone, leaving the buttons that do it; nil clears the action's key.
  public mutating func bind(_ action: ShifterAction, toKey key: ShifterKey?) {
    keys = keys.filter { $0.value != action }
    if let key { keys[key] = action }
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
