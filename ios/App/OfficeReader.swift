import SwiftUI
import WebKit

struct OfficeReader: View {
    let url: URL
    let format: String
    var excel: Bool { format == "excel" }
    var office: Bool { excel || format == "word" }
    @State private var web: WKWebView?
    @State private var search = ""
    @State private var problem: String?
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                if office {
                Button("Fit") { web?.evaluateJavaScript("fitOfficePage()") }
                Button { web?.evaluateJavaScript("changeOfficeZoom(-0.2)") } label: { Image(systemName:"minus.magnifyingglass") }
                Button { web?.evaluateJavaScript("changeOfficeZoom(0.2)") } label: { Image(systemName:"plus.magnifyingglass") }
                }
                TextField("Find",text:$search).textFieldStyle(.roundedBorder).onSubmit {
                    guard !search.isEmpty else { return }
                    web?.find(search,configuration:WKFindConfiguration()) { result in
                        if !result.matchFound { problem = "No matches found." }
                    }
                }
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
            }.padding(.horizontal)
            OfficeSurface(url:url,format:format,created:{ web = $0 })
        }.alert("W Reader",isPresented:Binding(get:{problem != nil},set:{ if !$0 { problem = nil } })) {
            Button("OK") {}
        } message:{ Text(problem ?? "") }
    }
}

private struct OfficeSurface: UIViewRepresentable {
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
