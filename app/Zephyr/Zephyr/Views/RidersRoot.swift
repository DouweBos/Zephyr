// Views/RidersRoot.swift
// Zephyr
//
// Above the shell: "Who's riding?" while it asks, otherwise the riding rider's shell, rebuilt for each rider so no
// screen keeps another rider's state.

import SwiftUI
import ZephyrKit

struct RidersRoot: View {
    @Environment(Riders.self) private var riders

    var body: some View {
        if riders.showsPicker {
            RiderPickerView(choices: riders.choices, startsWithoutAsking: riders.startsWithoutAsking != nil,
                            choose: { rider, alone in Task { await riders.choose(rider, startWithoutAsking: alone) } },
                            add: riders.addRider)
                .task { await riders.prepare() }
        } else {
            RootView()
                .environment(riders.session)
                .defaultAppStorage(riders.session.preferences)
                .id(ObjectIdentifier(riders.session))
                .task(id: ObjectIdentifier(riders.session)) { await riders.startSession() }
        }
    }
}

extension Riders {
    /// The riders as the picker and switcher list them.
    var choices: [RiderChoice] {
        let last = roster.lastRider?.id
        return riders.map { RiderChoice(rider: $0, isSignedIn: isSignedIn($0), isDefault: $0.id == last) }
    }
}
