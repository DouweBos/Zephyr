import Foundation

/// A push token's kind: a Live Activity's own token, or the phone's for alerts.
public enum PushTokenKind: String, Codable, Sendable { case activity, device }

/// Which APNs a token belongs to: Debug builds get sandbox tokens, TestFlight and App Store builds production ones.
public enum PushEnvironment: String, Codable, Sendable { case production, sandbox }

extension ZephyrAPI {
  private struct Done: Decodable {}

  public func registerPushToken(_ token: String, kind: PushTokenKind, environment: PushEnvironment) async throws {
    struct Body: Encodable { var token: String; var kind: PushTokenKind; var environment: PushEnvironment }
    let _: Done = try await send("POST", "api/push/tokens", body: Body(token: token, kind: kind, environment: environment))
  }

  /// Updates or ends the companion's Live Activity through the Worker, while the phone's link to the Mac is down.
  /// The content state is ActivityKit's own encoding (a default `JSONEncoder`), since the phone decodes it so. `date` is
  /// when an update goes stale, or when an ended activity leaves the lock screen.
  public func pushCompanion(token: String, end: Bool, state: CompanionLiveState, date: Date?, urgent: Bool) async throws {
    struct Body: Encodable {
      var token: String
      var event: String
      var contentState: JSONValue
      var staleDate: Double?
      var dismissalDate: Double?
      var urgent: Bool
    }
    let contentState = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(state))
    let body = Body(token: token, event: end ? "end" : "update", contentState: contentState,
                    staleDate: end ? nil : date?.timeIntervalSince1970, dismissalDate: end ? date?.timeIntervalSince1970 : nil,
                    urgent: urgent)
    let _: Done = try await send("POST", "api/push/activity", body: body)
  }

  /// An alert on each of the rider's phones.
  public func notify(title: String, body text: String) async throws {
    struct Body: Encodable { var title: String; var body: String }
    let _: Done = try await send("POST", "api/push/notify", body: Body(title: title, body: text))
  }
}
