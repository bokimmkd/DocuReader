import XCTest
import PDFKit
@testable import WReader

final class ProtectedShareTests: XCTestCase {
    func testSharedCopyRequiresPasswordAndOriginalStaysReadable() throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: temp) }
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x:0,y:0,width:200,height:200)).pdfData { ctx in
            ctx.beginPage()
            ("Invoice" as NSString).draw(at: CGPoint(x:10,y:10), withAttributes:nil)
        }
        try data.write(to: temp)
        let shared = try PDFSharing.export(temp, name:"Invoice.pdf", password:"example-pass")
        defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
        let copy = try XCTUnwrap(PDFDocument(url: shared))
        XCTAssertTrue(copy.isLocked)
        XCTAssertFalse(copy.unlock(withPassword:"wrong"))
        XCTAssertTrue(copy.unlock(withPassword:"example-pass"))
        XCTAssertEqual(copy.pageCount,1)
        XCTAssertEqual(try Data(contentsOf:temp),data)
    }
}
