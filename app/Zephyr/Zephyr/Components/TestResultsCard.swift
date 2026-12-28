// Components/TestResultsCard.swift
// Zephyr
//
// After a fitness test, indoors or in Zephyr Ride: what it measured and, for an FTP test, setting the new FTP.

import SwiftUI
import ZephyrKit

struct TestResultsCard: View {
    let results: [TestResult]
    let ftp: Double
    let suggestedFTP: Double?
    let accepted: Bool
    let accept: () -> Void

    private var isNoise: Bool { suggestedFTP.map { !FitnessTest.isRealChange($0, from: ftp) } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.xl) {
                ForEach(results, id: \.label) { result in
                    MetricTile(label: result.label, value: result.formatted)
                }
            }
            ForEach(results.compactMap(\.note), id: \.self) { note in
                Text(note).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            if isNoise {
                Text("Within test noise of your current \(Int(ftp)) W: no real change.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let suggestedFTP {
                Button(accepted ? "FTP set to \(Int(suggestedFTP)) W" : "Set FTP to \(Int(suggestedFTP)) W", action: accept)
                    .buttonStyle(.bordered)
                    .disabled(accepted)
            }
        }
    }
}

#Preview("Test results, new FTP") {
    TestResultsCard(results: [TestResult(label: "FTP", watts: 268, uncertainty: 0.08)], ftp: 250, suggestedFTP: 268,
                    accepted: false) {}
        .padding()
        .card()
        .padding()
        .background(Theme.background)
}
