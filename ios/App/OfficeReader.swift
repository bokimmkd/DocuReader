import SwiftUI
import WebKit
import PDFKit

private enum ExportPaper: String, CaseIterable {
    case a4 = "A4", a5 = "A5", letter = "Letter", legal = "Legal"

    var size: CGSize {
        switch self {
        case .a4: CGSize(width: 595, height: 842)
        case .a5: CGSize(width: 420, height: 595)
        case .letter: CGSize(width: 612, height: 792)
        case .legal: CGSize(width: 612, height: 1008)
        }
    }
}

struct OfficeReader: View {
    @EnvironmentObject var cabinet: Cabinet
    @State private var exportOptions=false
    @State private var destination=false
    @State private var output: PDFOutput?
    @State private var exportName=""
    @State private var landscape=false
    @State private var paper = ExportPaper.a4
    @State private var margin: CGFloat = 24
    @State private var preview = false
    @State private var rendering = false
    @State private var exported: Entry?
    var autoConvert=false
    @State private var autoHandled=false
    let displayName:String
    let url: URL
    let format: String
    var excel: Bool { format == "excel" }
    var office: Bool { excel || format == "word" }
    @State private var web: WKWebView?
    @State private var search = ""
    @State private var problem: String?
    @State private var searchOpen=false
    @State private var percent=100
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                if office {
                    Button { zoom(-0.1) } label:{ Image(systemName:"minus.magnifyingglass") }.accessibilityLabel("Zoom out")
                    Text("\(percent)%").font(.caption).monospacedDigit()
                    Button { zoom(0.1) } label:{ Image(systemName:"plus.magnifyingglass") }.accessibilityLabel("Zoom in")
                    Button { web?.evaluateJavaScript("fitOfficePage()"); updatePercent() } label:{Label("Fit",systemImage:"arrow.left.and.right")}
                }
                Spacer()
                Button { searchOpen=true } label:{Image(systemName:"magnifyingglass")}.accessibilityLabel("Find")
                Button {
                    guard let web else { return }
                    web.evaluateJavaScript(office ? "prepareOfficePrint(" + (excel ? "true" : "false") + ")" : "document.querySelector('#loading') ? 'Wait for document loading to finish.' : null") { value,error in
                        if let reason = error?.localizedDescription ?? value as? String { problem = reason; return }
                        let control = UIPrintInteractionController.shared
                        let info = UIPrintInfo(dictionary:nil)
                        info.orientation = excel ? .landscape : .portrait
                        control.printInfo = info
                        control.printFormatter = web.viewPrintFormatter()
                        control.present(animated:true)
                    }
                } label: { Image(systemName:"printer") }
                Button { landscape = excel || ["csv","pptx"].contains(format); exportName=(displayName as NSString).deletingPathExtension;exportOptions=true } label:{Image(systemName:"doc.badge.arrow.up")}.accessibilityLabel("Convert to PDF")
            }.padding(.horizontal)
            OfficeSurface(url:url,format:format,created:{ web = $0 })
                .task(id:web.map(ObjectIdentifier.init)) {
                    guard let web, autoConvert, !autoHandled else {return}
                    for _ in 0..<200 {
                        if Task.isCancelled {return}
                        if (try? await web.evaluateJavaScript("document.readyState === 'complete' && document.body && document.body.childElementCount > 0 && !document.querySelector('#loading')")) as? Bool == true {
                            autoHandled=true;landscape=excel || ["csv","pptx"].contains(format);exportName=(displayName as NSString).deletingPathExtension;exportOptions=true;return
                        }
                        try? await Task.sleep(for:.milliseconds(100))
                    }
                    if !Task.isCancelled { problem="The document is still loading. Use Convert to PDF when it opens." }
                }
        }.overlay {
            if searchOpen {
                BrandDialog(title:"Find in document",cancel:{searchOpen=false}) {
                    OutlinedDocumentField(title:"Search text or cell values",symbol:"magnifyingglass"){TextField("Search",text:$search)}
                    HStack {Spacer();Button("Close"){searchOpen=false};Button("Find"){
                        searchOpen=false;web?.find(search,configuration:WKFindConfiguration()) { result in if !result.matchFound {problem="No matches found."} }
                    }.disabled(search.isEmpty)}
                }
            } else if exportOptions {
                BrandDialog(title:"Convert to PDF",cancel:{exportOptions=false}) {
                OutlinedDocumentField(title:"File name",symbol:"doc"){TextField("File name",text:$exportName)}
                Picker("Orientation",selection:$landscape){ Text("Portrait").tag(false);Text("Landscape").tag(true) }
                Picker("Paper", selection: $paper) {
                    ForEach(ExportPaper.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Picker("Margins", selection: $margin) {
                    Text("Narrow").tag(CGFloat(12))
                    Text("Normal").tag(CGFloat(24))
                    Text("Wide").tag(CGFloat(48))
                }.pickerStyle(.segmented)
                HStack { Spacer();Button("Cancel"){exportOptions=false};Button("Preview PDF") {
                    rendering = true
                    Task { @MainActor in
                        do {
                            defer { rendering = false }
                            guard let web else {throw CocoaError(.fileReadUnknown)}
                            let issue=try await web.evaluateJavaScript(office ? "prepareOfficePrint(" + (landscape ? "true" : "false") + ")" : "document.querySelector('#loading') ? 'Document is not ready.' : null")
                            if let message=issue as? String { problem=message; exportOptions=false; return }
                            let bytes=try PaperRenderer(landscape: landscape, size: paper.size, margin: margin).render(web.viewPrintFormatter())
                            guard exportOptions else { return }
                            output = PDFOutput(bytes)
                            preview = true
                        } catch { problem=error.localizedDescription; exportOptions=false }
                    }
                }.disabled(rendering || !validPDFName(exportName))
                }
                }
            }
        }.sheet(isPresented: $preview, onDismiss: {
            if exportOptions { output = nil } else if output != nil { destination = true }
        }) {
            VStack {
                HStack {
                    Button("Back to options") { preview = false }
                    Spacer()
                    Button("Save PDF") { exportOptions = false; preview = false }
                        .buttonStyle(.borderedProminent)
                }.padding()
                if let output { ExportPreview(data: output.bytes) }
            }
        }
        .fileExporter(isPresented:$destination,document:output,contentType:.pdf,defaultFilename:exportName){ result in
            defer { output=nil }
            switch result {
            case .success(let url): do { exported=try cabinet.receive(url,save:true) } catch { problem=error.localizedDescription }
            case .failure(let e): if (e as NSError).code != NSUserCancelledError {problem=e.localizedDescription}
            }
        }.overlay {if let exported {PDFSavedDialog(entry:exported,cabinet:cabinet){self.exported=nil}}}
        .alert("W Reader",isPresented:Binding(get:{problem != nil},set:{ if !$0 { problem = nil } })) {
            Button("OK") {}
        } message:{ Text(problem ?? "") }
    }
    private func zoom(_ amount:Double) { web?.evaluateJavaScript("changeOfficeZoom("+String(amount)+")") { _,_ in updatePercent() } }
    private func updatePercent(){ web?.evaluateJavaScript("window.getOfficeZoom && window.getOfficeZoom()") { value,_ in if let n=value as? NSNumber {percent=Int((n.doubleValue*100).rounded())} } }

}

struct OfficeSurface: UIViewRepresentable {
    let url: URL
    let format: String
    var excel: Bool { format == "excel" }
    var office: Bool { excel || format == "word" }
    let created: (WKWebView) -> Void
    final class Coordinator: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
        let source: URL
        init(_ source:URL) { self.source = source }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
            replyHandler: @escaping (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true else {
                replyHandler(nil,"Invalid document request."); return
            }
            do {
                let size = try source.resourceValues(forKeys:[.fileSizeKey]).fileSize
                let ext = source.pathExtension.lowercased()
                let limit = ["txt","csv"].contains(ext) ? 8 : ["docx","xlsx"].contains(ext) ? 35 : 24
                guard let size, size <= limit * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
                let data = try Data(contentsOf:source,options:.mappedIfSafe)
                replyHandler(data.base64EncodedString(),nil)
            } catch { replyHandler(nil,error.localizedDescription) }
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            let localReader = url?.isFileURL == true && ["excel.html","word.html","txt.html","csv.html","odt.html","pptx.html","epub.html"].contains(url?.lastPathComponent ?? "")
            decisionHandler(localReader && action.navigationType != .linkActivated ? .allow : .cancel)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(url) }
    func makeUIView(context:Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(context.coordinator,contentWorld:.page,name:"documentBytes")
        let web = WKWebView(frame:.zero,configuration:config)
        web.navigationDelegate = context.coordinator
        if let file = Bundle.main.url(forResource: format,withExtension:"html",subdirectory:"Office") {
            web.loadFileURL(file,allowingReadAccessTo:file.deletingLastPathComponent())
        }
        DispatchQueue.main.async { created(web) }
        return web
    }
    func updateUIView(_ uiView:WKWebView,context:Context) {}
}


private struct ExportPreview: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(data: data)
        view.autoScales = true
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}
