// Ride/Summary/RideUploadStatus.swift
// Zephyr
//
// Where a finished ride's upload stands: kept on the Mac at once, then scored by the server, or waiting to go up.

import SwiftUI

enum RideUploadState: Equatable {
    /// Waiting on the save step: nothing has gone up.
    case unsaved
    /// Going up; the summary shows the ride's provisional values meanwhile.
    case sending
    /// The server has it and answered.
    case saved
    /// Offline or signed out: kept here, it goes up when the server can be reached.
    case waiting
}

struct RideUploadStatus: View {
    let state: RideUploadState

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            switch state {
            case .unsaved:
                Image(systemName: "tray.and.arrow.down").foregroundStyle(Theme.textSecondary)
                Text("Not saved yet")
            case .sending:
                ProgressView().controlSize(.small)
                Text("Uploading to Zephyr")
            case .saved:
                Image(systemName: "checkmark.icloud.fill").foregroundStyle(Theme.success)
                Text("Saved to Zephyr")
            case .waiting:
                Image(systemName: "icloud.slash").foregroundStyle(Theme.warning)
                Text("Saved on this Mac: it uploads when Zephyr can reach its server")
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.textSecondary)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Ride upload status") {
    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
        RideUploadStatus(state: .sending)
        RideUploadStatus(state: .saved)
        RideUploadStatus(state: .waiting)
    }
    .padding()
    .background(Theme.background)
}
