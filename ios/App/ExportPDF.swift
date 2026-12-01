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
    init(landscape:Bool){
        paper=CGRect(origin:.zero,size:landscape ? CGSize(width:842,height:595) : CGSize(width:595,height:842))
        super.init()
    }
    override var paperRect: CGRect { paper }
    override var printableRect: CGRect { paper.insetBy(dx:24,dy:24) }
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
