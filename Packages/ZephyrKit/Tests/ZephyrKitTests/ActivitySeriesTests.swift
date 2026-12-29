import Foundation
import Testing
@testable import ZephyrKit

struct ActivitySeriesTests {
  private func activity(seconds: Int, gps: Bool = false) -> Activity {
    let time = Array(0..<seconds)
    let streams = ActivityStreams(
      time: time, power: time.map { Double(200 + $0 % 10) }, heartRate: time.map { _ in 140 },
      cadence: time.map { $0 % 60 < 10 ? 0 : 90 },
      latlng: gps ? time.map { [52.0 + Double($0) * 0.0001, 5.0] } : nil,
      distance: gps ? nil : time.map { Double($0) * 10 }, altitude: time.map { Double($0) / 100 })
    return Activity(id: "a", source: .strava, externalId: "123", name: "Ride", sport: .ride, startDate: .now,
                    durationSec: seconds, streams: streams)
  }

  @Test func everyStreamBecomesABoundedChartLine() throws {
    let streams = try #require(activity(seconds: 7200).streams)
    #expect(ActivitySeries.kinds(in: streams) == ActivitySeries.Kind.allCases)
    for kind in ActivitySeries.Kind.allCases {
      let points = ActivitySeries.points(kind, in: streams)
      #expect(!points.isEmpty && points.count <= ActivitySeries.maxPoints)
    }
    #expect(abs((ActivitySeries.points(.speed, in: streams).last?.value ?? 0) - 36) < 0.01)
    #expect(ActivitySeries.summary(.cadence, in: streams)?.average == 90)
  }

  @Test func speedComesFromTheGPSTrackWithoutADistanceStream() throws {
    let streams = try #require(activity(seconds: 600, gps: true).streams)
    let speed = try #require(ActivitySeries.points(.speed, in: streams).last?.value)
    #expect(abs(speed - 40.03) < 0.2)
    #expect(ActivitySeries.kinds(in: nil).isEmpty)
  }

  @Test func onlyStravaRidesLinkToStrava() {
    #expect(activity(seconds: 60).stravaURL?.absoluteString == "https://www.strava.com/activities/123")
    var garmin = activity(seconds: 60)
    garmin.source = .garmin
    #expect(garmin.stravaURL == nil)
  }
}
