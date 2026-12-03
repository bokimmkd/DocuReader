import XCTest

final class DashboardAppearanceTests: XCTestCase {
    func testDashboardScreensInBothAppearances() {
        for appearance in ["Light", "Dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-appearance", appearance]
            app.launch()
            for (tab, landmark) in [("Home", "Open document"), ("Library", "Search name, category or tags"), ("Tools", "Sign PDF"), ("Settings", "Ad-free Lifetime")] {
                let button = app.buttons[tab].firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: 12))
                button.tap()
                let visibleLandmark = tab == "Library" ? app.textFields[landmark].firstMatch : app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", landmark)).firstMatch
                XCTAssertTrue(visibleLandmark.waitForExistence(timeout: 8), "Missing \(landmark) on \(tab)")
                let frame = XCTAttachment(screenshot: app.screenshot())
                frame.name = "\(appearance)-\(tab)"
                frame.lifetime = .keepAlways
                add(frame)
            }
            app.terminate()
        }
    }
}
