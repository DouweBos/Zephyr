import Foundation
import ZephyrKit
@testable import Zephyr

extension AppSession {
    /// A planned ride to test with: today's, or on a day without one (the fixture rider rests some days), the next one
    /// still planned this week, so ride tests don't depend on the day they run.
    var plannedRideThisWeek: PlannedSession? {
        let rides = (training.todaysSessions + (training.currentWeek?.sessions ?? []))
            .filter { $0.kind.isRide && $0.status == .planned && $0.rideTemplate != nil }
        return rides.first
    }
}
