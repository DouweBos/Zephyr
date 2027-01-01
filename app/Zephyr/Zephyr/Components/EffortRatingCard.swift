// Components/EffortRatingCard.swift
// Zephyr
//
// "How hard was it?": the rider's session RPE for a finished strength session or ride. A strength rating sets its load;
// ride ratings with power calibrate how RPE becomes load.

import SwiftUI
import ZephyrKit

struct EffortRatingCard: View {
    let rating: Int?
    let isStrength: Bool
    /// Rated rides with power so far, while the calibration still needs more.
    let ratedRides: Int?
    let onRate: (Int) -> Void

    var body: some View {
        LabeledContent {
            Picker("Session effort", selection: Binding(get: { rating }, set: { $0.map(onRate) })) {
                if rating == nil { Text("Not rated").tag(Int?.none) }
                ForEach(1...10, id: \.self) { rpe in
                    Text("\(rpe) · \(FinishStrengthSheet.effortName(rpe))").tag(Int?.some(rpe))
                }
            }
            .labelsHidden()
            .accessibilityLabel("Session effort")
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("How hard was it?").font(.cardTitle)
                Text(caption).font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
    }

    private var caption: String {
        if isStrength { return "Rate the whole session. It sets the load." }
        guard let ratedRides else { return "Your effort for the whole ride. Your rides calibrate how strength effort becomes load." }
        return "Your effort for the whole ride. \(ratedRides) of \(RPECalibration.ridesNeeded) rated rides with power to calibrate strength load."
    }
}

#Preview("Effort rating") {
    VStack {
        EffortRatingCard(rating: nil, isStrength: true, ratedRides: nil) { _ in }
        EffortRatingCard(rating: 6, isStrength: false, ratedRides: 7) { _ in }
    }
    .padding()
    .background(Theme.background)
}
