import SwiftUI
import QuickLook
import PDFKit

struct Preview: UIViewControllerRepresentable {
    let url: URL
    final class DataSource: NSObject, QLPreviewControllerDataSource {
        var url: NSURL
        init(_ url: URL) { self.url = url as NSURL }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url }
    }
    func makeCoordinator() -> DataSource { DataSource(url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}
}

struct PDFSurface: UIViewRepresentable {
    let view: PDFView
    func makeUIView(context: Context) -> PDFView { view }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}

struct Reader: View {
    @EnvironmentObject var store: LifetimeStore
    @EnvironmentObject var library: Cabinet
    @Environment(\.dismiss) var dismiss
    let entry: Entry
    var startsInBookMode = false
    @State private var pdf = PDFView()
    @State private var page = 0
    @State private var total = 0
    @State private var password = ""
    @State private var locked = false
    @State private var problem: String?
    @State private var book = false
    @State private var pdfBook = false
    @State private var pdfMarks: [Int] = []
    @State private var markRequest: MarkRequest?
    @State private var query = ""
    @State private var finding = false
    @State private var share: URL?
    @AppStorage("rememberPage") private var remember = true

    var body: some View {
        NavigationStack {
            Group {
                if entry.ext == "pdf" {
                    VStack(spacing: 4) {
                        if locked {
                            SecureField("PDF password", text: $password).textFieldStyle(.roundedBorder)
                            Button("Unlock") {
                                if pdf.document?.unlock(withPassword: password) == true { locked = false; setupPages() }
                                else { problem = "Incorrect password." }
                                password = ""
                            }
                        } else if finding {
                            TextField("Find text", text: $query).textFieldStyle(.roundedBorder).onSubmit { find() }
                        }
                        PDFSurface(view: pdf)
                        HStack {
                            Button { pdf.goToPreviousPage(nil) } label: { Image(systemName: "chevron.left") }.disabled(page == 0)
                            Text("\(total == 0 ? 0 : page + 1) / \(total)").monospacedDigit()
                            if pdfBook {
                                Menu("Bookmarks") {
                                    Button(pdfMarks.contains(page) ? "Remove bookmark" : "Add bookmark") {
                                        if pdfMarks.contains(page) { pdfMarks.removeAll { $0 == page } } else { pdfMarks.append(page); pdfMarks.sort() }
                                        UserDefaults.standard.set(pdfMarks,forKey:"pdf.book."+entry.id.uuidString)
                                    }
                                    ForEach(pdfMarks,id:\.self) { index in Button("Page \(index+1)") { if let p=pdf.document?.page(at:index){ pdf.go(to:p) } } }
                                }
                            }
                            Button { pdf.goToNextPage(nil) } label: { Image(systemName: "chevron.right") }.disabled(page + 1 >= total)
                        }.padding(6)
                    }.onAppear {
                        guard pdf.document == nil else { return }
                        pdfBook = startsInBookMode
                        if pdfBook { pdfMarks = UserDefaults.standard.array(forKey: "pdf.book." + entry.id.uuidString) as? [Int] ?? [] }
                        pdf.displayMode = .singlePageContinuous
                        pdf.autoScales = true
                        pdf.document = PDFDocument(url: library.url(entry))
                        if pdf.document == nil { problem = "Unable to open this PDF." }
                        locked = pdf.document?.isLocked == true
                        if !locked { setupPages() }
                    }.onReceive(NotificationCenter.default.publisher(for: .PDFViewPageChanged, object: pdf)) { _ in
                        if let current = pdf.currentPage, let doc = pdf.document { page = doc.index(for: current) }
                    }.onDisappear { if remember && !locked && total > 0 { library.edit(entry.id) { $0.page = page } } }
                } else if ["docx","xlsx","txt","csv","epub","odt","pptx"].contains(entry.ext) {
                    OfficeReader(displayName:entry.name,url: library.url(entry), format: ["xlsx":"excel","docx":"word"][entry.ext] ?? entry.ext)
                } else { Preview(url: library.url(entry)) }
            }
            .navigationTitle(entry.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if ["txt","epub"].contains(entry.ext) { Button("Book mode") { book = true } }
                        if entry.ext == "pdf", !locked {
                            Button(pdfBook ? "Document view" : "Book mode") {
                                pdfBook.toggle()
                                pdfMarks=UserDefaults.standard.array(forKey:"pdf.book."+entry.id.uuidString) as? [Int] ?? []
                            }
                        }
                        Button("Share file") {
                            do {
                                let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                                let dest = dir.appending(path: (entry.name as NSString).lastPathComponent)
                                try FileManager.default.copyItem(at: library.url(entry), to: dest)
                                share = dest
                            } catch { problem = error.localizedDescription }
                        }
                        Button("Save to Library") { library.edit(entry.id) { $0.saved = true } }
                        if entry.ext == "pdf", !locked {
                            Button("Sign PDF") { markRequest = MarkRequest(entry:entry,mode:.sign,page:page) }
                            Button("Stamp PDF") { markRequest = MarkRequest(entry:entry,mode:.stamp,page:page) }
                            Button("Find") { finding.toggle() }
                            Button("Single page / Continuous scroll") {
                                pdf.displayMode = pdf.displayMode == .singlePage ? .singlePageContinuous : .singlePage
                            }
                            Button("Print") {
                                let control = UIPrintInteractionController.shared
                                control.printingItem = library.url(entry)
                                control.present(animated: true)
                            }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .safeAreaInset(edge:.bottom,spacing:0) { if !store.active { ReaderAdSlot() } }
        .fullScreenCover(isPresented:$book) { BookReader(entry:entry,url:library.url(entry)) }
        .fullScreenCover(item:$markRequest) { MarkPDF(request:$0) }
        .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) {
            if let share { ShareFile(url: share) }
        }
        .alert("W Reader", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }

    func setupPages() {
        total = pdf.document?.pageCount ?? 0
        if remember, let target = pdf.document?.page(at: min(entry.page, max(0, total - 1))) { pdf.go(to: target) }
    }
    func find() {
        guard !query.isEmpty, let doc = pdf.document else { return }
        if let result = doc.findString(query, fromSelection: pdf.currentSelection, withOptions: .caseInsensitive)
            ?? doc.findString(query, fromSelection: nil, withOptions: .caseInsensitive) {
            pdf.setCurrentSelection(result, animate: true)
            pdf.go(to: result)
        } else { problem = "No matches found." }
    }
}

struct ShareFile: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

