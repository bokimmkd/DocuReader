import XCTest

final class DashboardAppearanceTests: XCTestCase {
    func testLibraryMenusAndSignature() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-appearance","Light","-sample-library-pdf"]
        app.launch()
        app.buttons["Library"].tap()
        let actions = app.buttons["Actions for Sample guide.pdf"]
        func capture(_ name:String) {
            let shot = XCTAttachment(screenshot:app.screenshot())
            shot.name=name; shot.lifetime = .keepAlways; add(shot)
        }
        XCTAssertTrue(actions.waitForExistence(timeout:10))
        actions.tap()
        XCTAssertTrue(app.buttons["Locate file"].exists)
        capture("Library-actions")
        app.buttons["PDF tools"].tap()
        for item in ["Share with password","Add pages","Delete pages","Extract pages","Organize pages","Stamp PDF"] {
            XCTAssertTrue(app.buttons[item].exists, item)
        }
        capture("PDF-submenu")
        app.buttons["Extract pages"].tap()
        XCTAssertTrue(app.buttons["Keep pages"].waitForExistence(timeout:8))
        capture("Extract-dialog")
        app.textFields["e.g. 2, 5, 10-12"].tap()
        app.textFields["e.g. 2, 5, 10-12"].typeText("3,1")
        app.buttons["Keep pages"].tap()
        XCTAssertTrue(app.buttons["Page 2"].waitForExistence(timeout:8))
        XCTAssertFalse(app.buttons["Page 3"].exists)
        for title in ["Add","Extract","Left","Right","Delete","Rotate","Save new PDF","Tools"] { XCTAssertTrue(app.buttons[title].exists,title) }
        capture("Organizer")
        app.buttons["Page 2"].tap();app.buttons["Left"].tap();app.buttons["Rotate"].tap()
        XCTAssertFalse(app.buttons["Left"].isEnabled)
        app.buttons["Close"].tap()
        actions.tap();app.buttons["PDF tools"].tap();app.buttons["Stamp PDF"].tap()
        XCTAssertTrue(app.buttons["Preview"].waitForExistence(timeout:8))
        XCTAssertFalse(app.buttons["Save copy"].isEnabled)
        capture("Stamp-form")
        app.buttons["Preview"].tap()
        XCTAssertTrue(app.buttons["Save copy"].isEnabled)
        app.buttons["Cancel"].tap()
        actions.tap(); app.buttons["Rename"].tap()
        XCTAssertTrue(app.textFields["File name"].waitForExistence(timeout:8))
        capture("Edit-document")
        app.buttons["Cancel"].tap()
        actions.tap(); app.buttons["Sign PDF"].tap()
        XCTAssertTrue(app.buttons["Place signature"].waitForExistence(timeout:8))
        XCTAssertFalse(app.buttons["Place signature"].isEnabled)
        capture("Sign-PDF")
    }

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

