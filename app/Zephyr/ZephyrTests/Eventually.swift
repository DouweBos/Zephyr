import Foundation

/// Waits for work the app runs behind a tap (a Task that asks the backend) to land, up to `timeout`.
@MainActor
func eventually(_ timeout: Duration = .seconds(60), _ condition: () -> Bool) async {
    let clock = ContinuousClock()
    let end = clock.now + timeout
    while !condition(), clock.now < end { try? await Task.sleep(for: .milliseconds(20)) }
}
