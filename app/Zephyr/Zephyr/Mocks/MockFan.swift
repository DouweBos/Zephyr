// Mocks/MockFan.swift
// Zephyr
//
// A Headwind that only logs: each percent it's set to goes to `log stream` (subsystem dev.houwert.zephyr, category
// MockFan), so a scripted ride's fan can be read without hardware.

import Foundation
import Observation
import os

@MainActor
@Observable
final class MockFan: FanControlling {
    private(set) var state: TrainerState = .idle
    private(set) var devices: [FanDevice] = []
    private(set) var percent: Int?
    /// Every percent set, in order, for tests.
    @ObservationIgnored private(set) var history: [Int] = []

    static let headwind = FanDevice(id: UUID(), name: "HEADWIND A86B")
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "MockFan")

    init(connected: Bool = false) {
        if connected { connect(Self.headwind) }
    }

    func startScan() {
        if !isConnected { state = .scanning }
        devices = [Self.headwind]
    }

    func stopScan() {
        if state == .scanning { state = .idle }
    }

    func connect(_ device: FanDevice) {
        state = .connected(device.name)
    }

    func disconnect() {
        if (percent ?? 0) > 0 { setPercent(0) }
        state = .idle
        percent = nil
    }

    func reconnectRemembered() {}

    func setPercent(_ percent: Int) {
        guard isConnected else { return }
        self.percent = percent
        history.append(percent)
        Self.log.notice("fan \(percent > 0 ? "\(percent)%" : "off", privacy: .public)")
    }
}
