import XCTest

final class UpdateNoticeTests: XCTestCase {
    func testAutomaticNoticeLaterAndManualCheck() {
        let app = XCUIApplication()
        app.launchArguments = ["-simulate-newer-release"]
        app.launch()
        let notice = app.staticTexts["Update available"]
        XCTAssertTrue(notice.waitForExistence(timeout:10))
        XCTAssertTrue(app.buttons["Update"].exists)
        app.buttons["Later"].tap()
        app.buttons["Settings"].tap()
        XCTAssertFalse(notice.exists)
        let check = app.buttons["Check for updates"]
        if !check.isHittable { app.swipeUp() }
        check.tap()
        XCTAssertTrue(notice.waitForExistence(timeout:5))
    }
}
