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

final class DeviceFileTests: XCTestCase {
    func testConflictsAndMissingSource() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let original = folder.appendingPathComponent("Report.pdf")
        try Data([1]).write(to: original)
        let input = folder.appendingPathComponent("input.pdf")
        try Data([2]).write(to: input)
        let file = DeviceFile(source: input, name: "Report.pdf")
        XCTAssertThrowsError(try file.copy(to: folder, keepBoth: false))
        XCTAssertEqual(try file.copy(to: folder, keepBoth: true), "Report (1).pdf")
        XCTAssertEqual(try file.copy(to: folder, keepBoth: true), "Report (2).pdf")
        XCTAssertEqual(try Data(contentsOf: original), Data([1]))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("Report (2).pdf")), Data([2]))
        XCTAssertThrowsError(try DeviceFile(source: input, name: "../bad.pdf").copy(to: folder, keepBoth: true))
        try manager.removeItem(at: input)
        XCTAssertThrowsError(try file.copy(to: folder, keepBoth: true))
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: folder.path).count, 3)
    }
}
