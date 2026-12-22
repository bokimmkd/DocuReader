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
    var convertOnOpen = false
    @State private var namedCopy = ""
    @State private var converted: Entry?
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
    @State private var activeQuery = ""
    @State private var deviceFiles: [Entry] = []
    @State private var share: URL?
    @AppStorage("rememberPage") private var remember = true

    @State private var panel: String?
    @State private var pageNumber = ""
    @State private var editor: LibraryPDFTask?
    private var currentEntry: Entry { library.entries.first { $0.id == entry.id } ?? entry }
    private var isPDF: Bool { entry.ext == "pdf" }

    var body: some View {
        VStack(spacing:4) {
            header
            Group {
                if isPDF {
                    VStack(spacing: 2) {
                        if locked {
                            SecureField("PDF password", text: $password).textFieldStyle(.roundedBorder)
                            Button("Unlock") {
                                if pdf.document?.unlock(withPassword: password) == true { locked = false; setupPages() }
                                else { problem = "Incorrect password." }
                                password = ""
                            }
                        } else if !pdfBook {
                            toolRow
                            if !activeQuery.isEmpty {
                                HStack(spacing: 16) {
                                    Text(activeQuery).lineLimit(1)
                                    Spacer()
                                    Button { find(backwards: true) } label: { Image(systemName: "chevron.up") }
                                        .accessibilityLabel("Previous match")
                                    Button { find() } label: { Image(systemName: "chevron.down") }
                                        .accessibilityLabel("Next match")
                                    Button {
                                        pdf.highlightedSelections = []
                                        pdf.clearSelection()
                                        activeQuery = ""
                                    } label: { Image(systemName: "xmark") }
                                        .accessibilityLabel("Clear search")
                                }.padding(.horizontal).frame(minHeight: 36)
                            }
                        }
                        Divider()
                        PDFSurface(view:pdf).overlay(alignment:.bottom) {
                            if !locked && total > 0 {
                                HStack(spacing:12) {
                                    Button { pdf.goToPreviousPage(nil) } label:{ Image(systemName:"chevron.left").frame(width:32,height:36) }.disabled(page<=0).accessibilityLabel("Previous page")
                                    Text("\(page+1) / \(total)").font(.caption.bold()).monospacedDigit()
                                    Button { pdf.goToNextPage(nil) } label:{ Image(systemName:"chevron.right").frame(width:32,height:36) }.disabled(page+1>=total).accessibilityLabel("Next page")
                                }.padding(.horizontal,6).background(.regularMaterial,in:Capsule()).shadow(color:.black.opacity(0.14),radius:3,y:2).padding(.bottom,8)
                            }
                        }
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
                    OfficeReader(autoConvert:convertOnOpen,displayName:entry.name,url: library.url(entry), format: ["xlsx":"excel","docx":"word"][entry.ext] ?? entry.ext)
                } else {
                    Preview(url: library.url(entry)).onAppear {
                        if convertOnOpen && namedCopy.isEmpty { openConversion() }
                    }
                }
            }
        }
        .overlay { readerDialog }
        .modifier(DeviceExport(entries: $deviceFiles, cabinet: library))
        .overlay {
            if let converted {
                PDFSavedDialog(entry: converted, cabinet: library) { self.converted = nil }
            }
        }
        .fullScreenCover(item:$editor) { PageOrganizer(request:$0) }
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

    private var header: some View {
        HStack(spacing:8) {
            Button { dismiss() } label:{ Image(systemName:"arrow.left").frame(width:34,height:44) }.accessibilityLabel("Back")
            VStack(alignment:.leading,spacing:2) {
                Text(entry.name).font(.subheadline.bold()).lineLimit(1).truncationMode(.middle)
                Text(isPDF ? "\(total == 0 ? 0 : page+1) / \(total)" + (pdfBook ? " · Book mode" : "") : entry.ext.uppercased() + " · Offline viewing").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength:0)
            if isPDF && !locked {
                Button {
                    if pdfBook { toggleBookmark() } else { library.edit(entry.id) { $0.favorite.toggle(); if $0.favorite { $0.saved=true } } }
                } label:{Image(systemName:pdfBook ? (pdfMarks.contains(page) ? "bookmark.fill":"bookmark") : (currentEntry.favorite ? "star.fill":"star"))}
                .accessibilityLabel(pdfBook ? "Bookmark page":"Favorite")
            }
            Menu {
                if isPDF && !locked {
                    if pdfBook { Button("Bookmarks") { panel="Bookmarks" } }
                    Button(pdfBook ? "Document view" : "Book mode") { pdfBook.toggle(); loadMarks() }
                    Button(pdf.displayMode == .singlePage ? "Continuous scroll":"Single page") {
                        pdf.displayMode = pdf.displayMode == .singlePage ? .singlePageContinuous : .singlePage
                    }
                }
                if ["txt","epub"].contains(entry.ext) { Button("Book mode") { book=true } }
                if simpleFormat { Button("Convert to PDF",systemImage:"doc.badge.arrow.up"){openConversion()} }
                Button("Save to device", systemImage: "square.and.arrow.down") { deviceFiles = [currentEntry] }
                if !currentEntry.saved { Button("Save to Library",systemImage:"arrow.down.to.line") { library.edit(entry.id){ $0.saved=true } } }
                Button("Share file",systemImage:"square.and.arrow.up") { shareFile() }
                if isPDF && !locked {
                    Button("Sign PDF",systemImage:"signature") { openMark(.sign) }
                    Button("Share with password",systemImage:"lock") { panel="Share with password" }
                }
            } label:{ Image(systemName:"square.and.arrow.up").frame(width:32,height:40) }.accessibilityLabel("Share options")
            if isPDF && !locked {
                Button { let control=UIPrintInteractionController.shared; control.printingItem=library.url(entry); control.present(animated:true) } label:{Image(systemName:"printer").frame(width:32,height:40)}.accessibilityLabel("Print")
            }
        }.padding(.horizontal,8)
    }
    private var toolRow: some View {
        HStack {
            Button { panel="Pages" } label:{Label("Pages",systemImage:"square.grid.2x2")}
            Spacer()
            Button { panel="Find in document" } label:{Label("Find",systemImage:"magnifyingglass")}
            Spacer()
            Button("Go to") { pageNumber=String(page+1);panel="Go to page" }
            Spacer()
            Menu {
                Button("Organize pages",systemImage:"rectangle.3.group") { editor=LibraryPDFTask(entry:entry,action:.organize) }
                Button("Sign PDF",systemImage:"signature") { openMark(.sign) }
                Button("Stamp PDF",systemImage:"seal") { openMark(.stamp) }
            } label:{Label("Tools",systemImage:"wrench")}
        }.font(.subheadline.weight(.semibold)).padding(.horizontal,14).frame(minHeight:38)
    }
    private func openMark(_ mode:MarkMode) { markRequest=MarkRequest(entry:entry,mode:mode,page:page) }
    private func loadMarks() { pdfMarks=UserDefaults.standard.array(forKey:"pdf.book."+entry.id.uuidString) as? [Int] ?? [] }
    private func toggleBookmark() {
        if pdfMarks.contains(page) { pdfMarks.removeAll { $0==page } } else { pdfMarks.append(page);pdfMarks.sort() }
        UserDefaults.standard.set(pdfMarks,forKey:"pdf.book."+entry.id.uuidString)
    }
    private func go(_ index:Int) { if let target=pdf.document?.page(at:index) { pdf.go(to:target) }; panel=nil }
    private func shareFile() {
        do {
            share=try library.namedCopy(entry)
        } catch { problem=error.localizedDescription }
    }
    @ViewBuilder private var readerDialog: some View {
        if let panel {
            if panel == "Share with password" {
                PDFPasswordForm(cancel:{self.panel=nil}) { password in
                    do { share=try PDFSharing.export(library.url(entry),name:(entry.name as NSString).deletingPathExtension+"_protected.pdf",password:password);self.panel=nil }
                    catch { problem=error.localizedDescription }
                }
            } else {
                BrandDialog(title:panel,cancel:{self.panel=nil}) {
                    switch panel {
                    case "Convert to PDF":
                        OutlinedDocumentField(title:"New PDF name",symbol:"doc"){TextField("New PDF name",text:$namedCopy)}
                    case "Pages":
                        ScrollView { LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3)) {
                            ForEach(0..<total,id:\.self) { index in
                                if let p=pdf.document?.page(at:index) { PageTile(item:EditorPage(page:p),number:index+1,selected:page==index) { go(index) } }
                            }
                        } }.frame(height:310)
                    case "Bookmarks":
                        if pdfMarks.isEmpty { Text("Tap the bookmark icon to save your place.").font(.footnote) }
                        ForEach(pdfMarks,id:\.self) { i in Button("Page \(i+1)") { go(i) } }
                    case "Go to page":
                        OutlinedDocumentField(title:"Page (1–\(total))",symbol:"doc") { TextField("Page number",text:$pageNumber).keyboardType(.numberPad) }
                    default:
                        TextField("Search text",text:$query).textFieldStyle(.roundedBorder).onSubmit { self.panel=nil; startSearch() }
                    }
                    HStack {
                        Spacer();Button("Close"){self.panel=nil}
                        if panel=="Convert to PDF" { Button("Save PDF") { convertSimple() }.buttonStyle(.borderedProminent).disabled(!validPDFName(namedCopy)) }
                        if panel=="Go to page" { Button("Go") { if let n=Int(pageNumber) { go(n-1) } }.disabled((Int(pageNumber) ?? 0)<1 || (Int(pageNumber) ?? 0)>total) }
                        if panel=="Find in document" { Button("Find") { self.panel=nil; startSearch() }.disabled(query.isEmpty) }
                    }
                }
            }
        }
    }

    private var simpleFormat: Bool { ["jpeg","jpg","png","webp","rtf"].contains(entry.ext) }
    private func openConversion() { namedCopy=(entry.name as NSString).deletingPathExtension+".pdf";panel="Convert to PDF" }
    private func convertSimple() {
        do {
            let url=library.url(entry)
            let output:PDFDocument
            if entry.ext=="rtf" {
                let text=try NSAttributedString(url:url,options:[.documentType:NSAttributedString.DocumentType.rtf],documentAttributes:nil)
                let data=try PaperRenderer(landscape:false).render(UISimpleTextPrintFormatter(attributedText:text))
                guard let result=PDFDocument(data:data) else { throw CocoaError(.fileReadCorruptFile) }; output=result
            } else {
                guard let img=UIImage(contentsOfFile:url.path),let sheet=PDFPage(image:img) else { throw CocoaError(.fileReadCorruptFile) }
                output=PDFDocument(); output.insert(sheet,at:0)
            }
            converted=try storePDF(output,name:namedCopy,in:library);panel=nil
        } catch {problem=error.localizedDescription}
    }

    func setupPages() {
        total = pdf.document?.pageCount ?? 0
        if remember, let target = pdf.document?.page(at: min(entry.page, max(0, total - 1))) { pdf.go(to: target) }
    }
    private func startSearch() {
        activeQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        pdf.clearSelection()
        pdf.highlightedSelections = []
        find()
    }

    private func find(backwards: Bool = false) {
        let options: NSString.CompareOptions = backwards ? [.caseInsensitive, .backwards] : [.caseInsensitive]
        guard !activeQuery.isEmpty, let doc = pdf.document else { return }
        if let result = doc.findString(activeQuery, fromSelection: pdf.currentSelection, withOptions: options)
            ?? doc.findString(activeQuery, fromSelection: nil, withOptions: options) {
            result.color = UIColor.systemYellow.withAlphaComponent(0.5)
            pdf.highlightedSelections = [result]
            pdf.setCurrentSelection(result, animate: true)
            pdf.go(to: result)
        } else { activeQuery = ""; problem = "No matches found." }
    }
}

struct ShareFile: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

