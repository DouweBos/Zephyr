import Foundation
@testable import Zephyr

/// Waits for work the app runs behind a tap (a Task that asks the backend) to land, up to `timeout` of polls that
/// found the mock backend idle. Polls, not wall time: with the whole suite on one main actor, each hop the work makes
/// waits its turn as each poll does, and time the backend spends on other tests' calls doesn't count.
@MainActor
func eventually(_ timeout: Duration = .seconds(60), _ condition: () -> Bool) async {
    let poll = Duration.milliseconds(20)
    var idlePolls = 0
    while !condition(), poll * idlePolls < timeout {
        try? await Task.sleep(for: poll)
        if !MockBackend.shared.isAnswering { idlePolls += 1 }
    }
}
