import XCTest

final class ZephyrUITests: XCTestCase {
    @MainActor
    func testLaunchesWithMockData() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ZephyrMock", "YES"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }
}
