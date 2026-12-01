import XCTest
@testable import WReader

final class LibraryTests: XCTestCase {
    @MainActor
    func testRepeatedExternalOpenPromotesOneEntryAndClearProtectsSavedFile() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appending(path: "Example.txt")
        try Data("Local document".utf8).write(to: source)
        let cabinet = Cabinet()
        let first = try cabinet.receive(source, save: false)
        let second = try cabinet.receive(source, save: true)
        XCTAssertEqual(first.id, second.id)
        cabinet.cleanRecent(days: 1, clear: true)
        let saved = try XCTUnwrap(cabinet.entries.first { $0.id == first.id })
        XCTAssertNil(saved.recent)
        XCTAssertTrue(saved.saved)
        XCTAssertEqual(try Data(contentsOf: cabinet.url(saved)), try Data(contentsOf: source))
    }
}
