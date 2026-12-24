import Foundation

/// The Edge remote's wire protocol, unchanged from Freewheel: UTF-8 text, `|`-separated, split into 20-byte BLE
/// frames whose first byte carries flags (bit 0 marks the last frame).
///
///     Mac → Edge:  L|<count>   G|<page>|<title>|<cols>|<id>|<label>…   S|<page>|<status>
///     Edge → Mac:  H           V|<page>                                 A|<page>|<id>
public enum RemoteProtocol {
  public static let serviceUUID = "6e3a0001-5b1f-4c1e-9b8a-2c7d4f3e1a00"
  /// Mac → Edge, notify.
  public static let rxUUID = "6e3a0002-5b1f-4c1e-9b8a-2c7d4f3e1a00"
  /// Edge → Mac, write.
  public static let txUUID = "6e3a0003-5b1f-4c1e-9b8a-2c7d4f3e1a00"
  /// The Edge uses the default 23-byte ATT MTU: 20 bytes a frame, one of them flags.
  public static let framePayload = 19
  /// What fits on an Edge 840 in its smallest font.
  public static let statusLines = 2
  public static let statusLineChars = 24

  public static func frames(for message: String) -> [Data] {
    let bytes = Array(message.utf8)
    var frames: [Data] = []
    var start = 0
    repeat {
      let end = min(start + framePayload, bytes.count)
      var frame = Data([end == bytes.count ? 1 : 0])
      frame.append(contentsOf: bytes[start..<end])
      frames.append(frame)
      start = end
    } while start < bytes.count
    return frames
  }

  public static func clean(_ text: String) -> String { text.replacingOccurrences(of: "|", with: "/") }

  public static func fitStatus(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).prefix(statusLines).map { line in
      line.count <= statusLineChars ? String(line) : String(line.prefix(statusLineChars - 3)) + "..."
    }.joined(separator: "\n")
  }
}

/// Reassembles frames into messages.
public struct RemoteFrameReader {
  private var inbox = Data()

  public init() {}

  public mutating func receive(_ frame: Data) -> String? {
    guard let flags = frame.first else { return nil }
    inbox.append(frame.dropFirst())
    guard flags & 1 == 1 else { return nil }
    defer { inbox.removeAll() }
    return String(decoding: inbox, as: UTF8.self)
  }
}

public enum RemoteMessage: Equatable, Sendable {
  case hello
  case visible(page: Int)
  case action(page: Int, buttonID: String)

  public init?(_ text: String) {
    let fields = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    switch fields.first {
    case "H": self = .hello
    case "V": guard fields.count >= 2, let page = Int(fields[1]) else { return nil }
      self = .visible(page: page)
    case "A": guard fields.count >= 3, let page = Int(fields[1]) else { return nil }
      self = .action(page: page, buttonID: fields[2])
    default: return nil
    }
  }
}

public struct RemoteButton: Hashable, Sendable {
  public var id: String
  public var label: String

  public init(_ id: String, _ label: String) {
    self.id = id
    self.label = label
  }

  /// Leaves a grid cell empty.
  public static let spacer = RemoteButton("", "")
}

/// One screen on the Edge. The Mac defines them all; the Edge only renders.
@MainActor
public protocol RemotePage: AnyObject {
  var title: String { get }
  var columns: Int { get }
  /// May change over time (Play vs Pause); the hub re-sends the layout when it does.
  func buttons() -> [RemoteButton]
  /// Two short lines at most. Polled while the page is visible.
  func status() async -> String
  func perform(_ buttonID: String) async
}
