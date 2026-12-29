// Domain/TrainingStore+Compliance.swift
// Zephyr
//
// How a session's ride followed its workout: kept with rides in Zephyr, scored from the streams for imported ones.

import Foundation
import ZephyrKit

extension TrainingStore {
    func compliance(of activity: Activity, for session: PlannedSession) -> WorkoutCompliance? {
        if let stored = activity.compliance { return stored }
        guard activity.source != .zephyr, let template = session.rideTemplate, let variant = session.kind.variant else { return nil }
        let key = "\(activity.id)|\(template.id)|\(variant.rawValue)|\(Int(ftp.rounded()))"
        if let cached = complianceCache[key] { return cached }
        let scored = ImportedCompliance.score(activity, template: template, variant: variant, ftp: ftp, plannedTSS: session.plannedTSS)
        complianceCache[key] = scored
        return scored
    }
}
