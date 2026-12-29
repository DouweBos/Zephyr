// Domain/HealthKitSource.swift
// Zephyr
//
// Reads HRV (SDNN), resting heart rate and sleep from HealthKit on iPhone, whichever app or device wrote them.

#if os(iOS)
import Foundation
import HealthKit
import ZephyrKit

final class HealthKitSource: HealthReadingsSource {
    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var types: Set<HKObjectType> {
        [HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.restingHeartRate), HKCategoryType(.sleepAnalysis)]
    }

    func requestAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: types)
    }

    func readings(from start: Date, to end: Date) async throws -> HealthReadings {
        let span = HKQuery.predicateForSamples(withStart: start, end: end)
        async let hrv = quantities(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), in: span, sourced: true)
        async let resting = quantities(.restingHeartRate, unit: .count().unitDivided(by: .minute()), in: span)
        async let sleep = nights(in: span)
        return try await HealthReadings(hrv: hrv, restingHeartRate: resting, sleep: sleep)
    }

    /// `sourced` names the device on each sample: HRV's baseline keeps to one source.
    private func quantities(_ id: HKQuantityTypeIdentifier, unit: HKUnit, in span: NSPredicate,
                            sourced: Bool = false) async throws -> [HealthSample] {
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: span)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: store).map {
            HealthSample(date: $0.startDate, value: $0.quantity.doubleValue(for: unit),
                         source: sourced ? $0.sourceRevision.source.name : nil)
        }
    }

    /// One night per morning. Several sources (a watch and a ring) overlap, so the one that saw the most sleep wins.
    private func nights(in span: NSPredicate) async throws -> [SleepNight] {
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: span)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples = try await query.result(for: store)
        let calendar = Calendar.training
        // Shifted by 12 hours, so a night that starts before midnight belongs to the morning it ends on.
        let morning = { (sample: HKCategorySample) in calendar.startOfDay(for: sample.endDate.addingTimeInterval(12 * 3600)) }
        return Dictionary(grouping: samples, by: morning).compactMap { day, samples in
            let bySource = Dictionary(grouping: samples) { $0.sourceRevision.source.bundleIdentifier }
            return bySource.values.map { Self.night(day, $0) }.max { $0.asleep < $1.asleep }
        }
        .filter { $0.asleep > 0 }
        .sorted { $0.date < $1.date }
    }

    private static func night(_ day: Date, _ samples: [HKCategorySample]) -> SleepNight {
        let total = { (values: Set<HKCategoryValueSleepAnalysis>) in
            samples.filter { HKCategoryValueSleepAnalysis(rawValue: $0.value).map(values.contains) ?? false }
                .reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
        }
        let asleep = total(HKCategoryValueSleepAnalysis.allAsleepValues)
        let staged = total([.asleepCore, .asleepDeep, .asleepREM]) > 0
        return SleepNight(date: day, asleep: asleep, deep: staged ? total([.asleepDeep]) : nil,
                          rem: staged ? total([.asleepREM]) : nil)
    }
}
#endif
