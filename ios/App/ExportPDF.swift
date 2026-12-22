import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct PDFOutput: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data=configuration.file.regularFileContents else {throw CocoaError(.fileReadCorruptFile)}
        bytes=data
    }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper {FileWrapper(regularFileWithContents:bytes)}
}

final class PaperRenderer: UIPrintPageRenderer {
    let paper: CGRect
    let margin: CGFloat
    init(landscape: Bool, size: CGSize = CGSize(width: 595, height: 842), margin: CGFloat = 24) {
        self.margin = margin
        paper = CGRect(origin: .zero, size: landscape ? CGSize(width: size.height, height: size.width) : size)
        super.init()
    }
    override var paperRect: CGRect { paper }
    override var printableRect: CGRect { paper.insetBy(dx:margin,dy:margin) }
    func render(_ formatter:UIPrintFormatter) throws -> Data {
        addPrintFormatter(formatter,startingAtPageAt:0)
        let count=numberOfPages
        guard count>0 else {throw CocoaError(.fileWriteUnknown)}
        prepare(forDrawingPages:NSRange(location:0,length:count))
        return UIGraphicsPDFRenderer(bounds:paper).pdfData { ctx in
            for i in 0..<count { ctx.beginPage();drawPage(at:i,in:paper) }
        }
    }
}
