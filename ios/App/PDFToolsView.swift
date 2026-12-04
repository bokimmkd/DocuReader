import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct LibraryPDFTask: Identifiable {
    let id = UUID()
    let entry: Entry
    let action: DocumentAction
}

struct PDFToolsView: View {
    var request: LibraryPDFTask? = nil
    @Environment(\.dismiss) private var dismiss
    var convert: () -> Void = {}
    struct Item: Identifiable { let id = UUID(); let page: PDFPage }
    @EnvironmentObject var cabinet: Cabinet
    @State private var items: [Item] = []
    @State private var selected = Set<UUID>()
    @State private var picking = false
    @State private var append = false
    @State private var pickMode: MarkMode?
    @State private var markRequest: MarkRequest?
    @State private var name = ""
    @State private var saved: Entry?
    @State private var problem: String?
    @State private var confirm = false
    @State private var pending: [Item] = []
    var body: some View {
        ScrollView {
          VStack(alignment:.leading,spacing:7) {
            if let request {
                HStack {
                    Button { dismiss() } label: { Image(systemName:"xmark").frame(width:40,height:44) }.accessibilityLabel("Close")
                    Text(request.action.rawValue).font(.title3.bold())
                    Spacer()
                }
                Text(request.entry.name).font(.subheadline).lineLimit(1)
            } else {
            tool("Convert to PDF","Documents, books or images · Save as PDF","doc.richtext",.blue,convert)
            Link(destination:URL(string:"https://scancabinet.app")!){card("Scan with ScanCabinet","Scan paper documents to PDF","doc.viewfinder",.teal)}
            Text("PDF Tools").font(.headline)
            Text("Edit pages. Keep your original unchanged.").font(.footnote).foregroundStyle(.secondary)
            Group {
                tool("Sign PDF","Draw, place and reuse your signature","signature",.blue){ pickMode = .sign; picking = true }
                tool("Add Pages","Import pages from another PDF","plus.rectangle.on.rectangle",.red){pickMode=nil;append=false;picking=true}
                tool("Extract Pages","Save selected pages to a new PDF","scissors",.blue){pickMode=nil;append=false;picking=true}
                tool("Organize Pages","Reorder, rotate or delete pages","arrow.up.arrow.down",.purple){pickMode=nil;append=false;picking=true}
                tool("Stamp PDF","Place a stamp on a PDF","seal",.orange){ pickMode = .stamp; picking = true }
            }
            }
            if !items.isEmpty {
                if request == nil || request?.action == .add || request?.action == .organize {
                    Button("Add pages from another PDF") { pickMode = nil; append = true; picking = true }
                }
                Button(selected.count == items.count ? "Clear selection" : "Select all") {
                        selected = selected.count == items.count ? [] : Set(items.map(\.id))
                    }
            }
            if !items.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()),count:3)) {
                    ForEach(Array(items.enumerated()), id:\.element.id) { idx, item in
                        Button {
                            if !selected.insert(item.id).inserted { selected.remove(item.id) }
                        } label: {
                            VStack {
                                Image(uiImage:item.page.thumbnail(of:CGSize(width:100,height:130),for:.cropBox)).resizable().scaledToFit()
                                Label("\(idx+1)",systemImage:selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            }
                        }.buttonStyle(.borderless)
                    }
                }
                if request == nil || request?.action == .organize {
                Button("Rotate selected") {
                    items = items.map { item in
                        guard selected.contains(item.id), let page = item.page.copy() as? PDFPage else { return item }
                        page.rotation = (page.rotation + 90) % 360
                        return Item(page:page)
                    }
                    selected.removeAll()
                }.disabled(selected.isEmpty)
                HStack {
                    Button("Move left") { move(back:true) }
                    Spacer()
                    Button("Move right") { move(back:false) }
                }.buttonStyle(.borderless).disabled(selected.count != 1)
                }
                if request == nil || request?.action == .organize || request?.action == .delete {
                Button("Delete selected",role:.destructive) { items.removeAll { selected.contains($0.id) }; selected.removeAll() }.disabled(selected.isEmpty || selected.count == items.count)
                }
                TextField("New PDF name",text:$name)
                if request?.action != .extract { Button("Save new PDF") { pending = items; confirm = true } }
                if request == nil || request?.action == .extract || request?.action == .organize {
                Button("Extract selected pages") { pending = items.filter { selected.contains($0.id) }; confirm = true }.disabled(selected.isEmpty)
                }
            }
          }
        }.padding(.horizontal, request == nil ? 0 : 14)
        .task(id:request?.id) {
            guard let request else { return }; do { try load(cabinet.url(request.entry), append:false, title:request.entry.name) } catch { problem=error.localizedDescription }
        }.fileImporter(isPresented:$picking,allowedContentTypes:[.pdf]) { result in
            do {
                let u = try result.get()
                if let mode = pickMode {
                    pickMode = nil
                    markRequest = MarkRequest(entry:try cabinet.receive(u,save:false),mode:mode,page:0); return
                }
                let scope = u.startAccessingSecurityScopedResource()
                defer { if scope { u.stopAccessingSecurityScopedResource() } }
                try load(u, append:append, title:u.lastPathComponent)
            } catch { if (error as NSError).code != NSUserCancelledError { problem = error.localizedDescription } }
        }.confirmationDialog("Save a new PDF? Forms, annotations and digital signatures may change.",isPresented:$confirm) {
            Button("Save to Library") { save() }
        }.alert("W Reader", isPresented:Binding(get:{problem != nil},set:{if !$0 {problem=nil}})){Button("OK") {}} message:{Text(problem ?? "")}
        .fullScreenCover(item:$markRequest) { MarkPDF(request:$0) }.fullScreenCover(item:$saved) { Reader(entry:$0) }
    }
    private func load(_ url:URL, append:Bool, title:String) throws {
        guard let pdf=PDFDocument(data:try Data(contentsOf:url)), !pdf.isLocked, pdf.pageCount>0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let pages = try (0..<pdf.pageCount).map { index -> Item in
            guard let page = pdf.page(at:index)?.copy() as? PDFPage else { throw CocoaError(.fileReadCorruptFile) }
            return Item(page:page)
        }
        if append { items += pages }
        else { items=pages; selected=[]; name=(title as NSString).deletingPathExtension + " edited" }
    }
    func tool(_ title:String,_ sub:String,_ icon:String,_ color:Color,_ tap:@escaping ()->Void)->some View {
        Button(action:tap){card(title,sub,icon,color)}.buttonStyle(.plain)
    }
    func card(_ title:String,_ sub:String,_ icon:String,_ color:Color)->some View {
        HStack(spacing:10){
            if icon == "doc.viewfinder" {
                Image("ScanCabinet").resizable().scaledToFit().frame(width:38,height:38).clipShape(RoundedRectangle(cornerRadius:8))
            } else {
                Image(systemName:icon).foregroundStyle(color).frame(width:38,height:38).background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
             }
            VStack(alignment:.leading,spacing:2){Text(title).font(.subheadline.bold()).foregroundStyle(.primary);Text(sub).font(.caption).foregroundStyle(.secondary)}
            Spacer();Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
        }.padding(8).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(Color.secondary.opacity(0.3)))
    }
    func move(back:Bool) {
        guard let i = items.firstIndex(where:{ selected.contains($0.id) }) else { return }
        let j = back ? i - 1 : i + 1
        if items.indices.contains(j) { items.swapAt(i,j) }
    }
    func save() {
        let document = PDFDocument()
        for item in pending {
            guard let page = item.page.copy() as? PDFPage else { problem = "Unable to copy page."; return }
            document.insert(page,at:document.pageCount)
        }
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let stem = (name as NSString).lastPathComponent.trimmingCharacters(in:.whitespacesAndNewlines)
            let filename = stem.isEmpty || stem == "." || stem == ".." ? "Edited.pdf" : (stem.lowercased().hasSuffix(".pdf") ? stem : stem + ".pdf")
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let url = dir.appending(path:filename)
            guard document.write(to:url) else { throw CocoaError(.fileWriteUnknown) }
            saved = try cabinet.receive(url,save:true)
        } catch { problem = error.localizedDescription }
    }
}

