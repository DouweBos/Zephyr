import Foundation

/// `@` in the assistant's composer picks a session, workout, ride or route. The composer shows `@Title`; the sent
/// message carries it as a zephyr:// link, so Claude has the id and the bubble a link.
nonisolated public struct AssistantMention: Identifiable, Hashable, Sendable, Codable {
  public var link: URL
  public var title: String
  /// A second line for the picker: a date, a length, a load.
  public var detail: String?

  public init(link: ZephyrLink, title: String, detail: String? = nil) {
    self.link = link.url
    self.title = title
    self.detail = detail
  }

  public var id: String { link.absoluteString }
  public var zephyrLink: ZephyrLink? { ZephyrLink(url: link) }

  /// What the composer shows; brackets would break the Markdown link it becomes.
  public var token: String {
    let clean = title.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
      .split(whereSeparator: \.isNewline).joined(separator: " ")
    return "@" + (clean.isEmpty ? "Untitled" : clean)
  }
}

nonisolated public enum AssistantMentions {
  /// The `@query` the caret is in: the `@` starts the text or follows whitespace, no line break or more than four
  /// words follow it, and it doesn't start a mention already picked. Ranges are UTF-16, as text views count.
  public static func query(in text: String, caret: Int, excluding tokens: [String] = []) -> (range: NSRange, query: String)? {
    let string = text as NSString
    guard caret > 0, caret <= string.length else { return nil }
    let before = string.substring(to: caret) as NSString
    let at = before.range(of: "@", options: .backwards)
    guard at.location != NSNotFound else { return nil }
    if at.location > 0 {
      let previous = before.substring(with: NSRange(location: at.location - 1, length: 1))
      guard previous.rangeOfCharacter(from: .whitespacesAndNewlines) != nil else { return nil }
    }
    let rest = string.substring(from: at.location)
    guard !tokens.contains(where: { rest.hasPrefix($0) }) else { return nil }
    let query = before.substring(from: at.location + 1)
    guard !query.contains(where: \.isNewline), !query.hasPrefix(" "), query.count <= 40,
      query.split(separator: " ", omittingEmptySubsequences: false).count <= 4
    else { return nil }
    return (NSRange(location: at.location, length: caret - at.location), query)
  }

  /// The text with `range` replaced by the mention's token and a space, and the caret after it.
  public static func insert(_ mention: AssistantMention, replacing range: NSRange, in text: String) -> (text: String, caret: Int) {
    let replacement = mention.token + " "
    let result = (text as NSString).replacingCharacters(in: range, with: replacement)
    return (result, range.location + (replacement as NSString).length)
  }

  /// The message as sent: each mention still in the text becomes a Markdown link to it.
  public static func resolve(_ text: String, mentions: [AssistantMention]) -> String {
    var result = text
    // Longest first, so "@Sweet spot 3x15" isn't cut short by an "@Sweet spot" mention.
    for mention in Set(mentions).sorted(by: { $0.token.count > $1.token.count }) {
      result = result.replacingOccurrences(of: mention.token, with: "[\(mention.token)](\(mention.link.absoluteString))")
    }
    return result
  }

  /// Markdown links to zephyr:// as their labels, for titles and recalling a sent message.
  public static func plain(_ text: String) -> String {
    guard let pattern = try? Regex(#"\[([^\]]*)\]\(zephyr://[^)\s]+\)"#) else { return text }
    return text.replacing(pattern) { String($0.output[1].substring ?? "") }
  }
}
