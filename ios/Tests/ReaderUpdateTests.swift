import XCTest
@testable import WReader

final class ReaderUpdateTests: XCTestCase {
    func testVersionAndBuildOrdering() {
        let local = ReaderRelease(version:"1.9", build:7)
        XCTAssertTrue(ReaderRelease(version:"1.10",build:nil).isNewer(than:local))
        XCTAssertTrue(ReaderRelease(version:"1.9.0",build:8).isNewer(than:local))
        XCTAssertFalse(ReaderRelease(version:"1.9",build:7).isNewer(than:local))
        XCTAssertFalse(ReaderRelease(version:"1.9",build:nil).isNewer(than:local))
        XCTAssertFalse(ReaderRelease(version:"1.8",build:100).isNewer(than:local))
    }
}
