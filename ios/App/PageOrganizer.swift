import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct EditorPage: Identifiable {
    let id = UUID()
    let page: PDFPage
}

enum PageRange {
    static func indexes(_ text: String, count: Int) -> [Int]? {
        var seen = Set<Int>()
        var result: [Int] = []
        for token in text.replacingOccurrences(of: "–", with: "-").components(separatedBy: ",") {
            let parts = token.components(separatedBy: "-").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard parts.count <= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
                  let first = Int(parts[0]), let last = Int(parts.last!), first >= 1, first <= last, last <= count else { return nil }
            for n in first...last where seen.insert(n).inserted { result.append(n - 1) }
        }
        return result.isEmpty ? nil : result
    }
}

struct PageTile: View {
    let item: EditorPage
    let number: Int
    let selected: Bool
    let tap: () -> Void
    @State private var thumbnail: UIImage?

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 2) {
                Group {
                    if let thumbnail { Image(uiImage: thumbnail).resizable().scaledToFit() }
                    else { Color.clear }
                }.frame(maxWidth: .infinity).frame(height: 112).padding(4)
                Text(String(number)).font(.caption).padding(.bottom, 5)
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected ? Color.blue : Color.secondary.opacity(0.35), lineWidth: selected ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white,.blue).padding(5) }
            }
        }.buttonStyle(.plain).accessibilityLabel("Page \(number)").accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: item.id) { thumbnail = item.page.thumbnail(of: CGSize(width: 276, height: 336), for: .cropBox) }
    }
}

struct PageOrganizer: View {
    let request: LibraryPDFTask
    var chooseTab: ((Int) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var cabinet: Cabinet
    @State private var pages: [EditorPage] = []
    @State private var selection = Set<UUID>()
    @State private var adding = false
    @State private var incoming: [EditorPage] = []
    @State private var included = Set<UUID>()
    @State private var range = ""
    @State private var dialog: Dialog?
    @State private var name = ""
    @State private var saved: Entry?
    @State private var error: String?
    private enum Dialog { case extract, add, start, save }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)
    private var single: Int? { selection.count == 1 ? pages.firstIndex { selection.contains($0.id) } : nil }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "arrow.left").frame(width: 40, height: 44) }.accessibilityLabel("Close")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Organize Pages").font(.headline)
                    Text("\(pages.count) \(pages.count == 1 ? "page" : "pages") · New document").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack {
                Text(request.entry.name).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(selection.count == pages.count && !pages.isEmpty ? "Clear selection" : "Select all") {
                    selection = selection.count == pages.count ? [] : Set(pages.map(\.id))
                }.font(.subheadline.weight(.semibold))
            }.padding(.horizontal, 6).frame(minHeight: 34)
            Divider()
            ScrollView { grid(pages, picked: $selection).padding(2) }.frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 0) {
                action("Add","plus.square.fill") { adding = true }
                action("Extract","scissors") {
                    if selection.isEmpty { range = ""; dialog = .extract }
                    else { pages.removeAll { !selection.contains($0.id) }; selection = [] }
                }
                action("Left","chevron.left",enabled: (single ?? 0) > 0) { if let single { pages.swapAt(single,single-1) } }
                action("Right","chevron.right",enabled: single.map { $0 + 1 < pages.count } ?? false) { if let single { pages.swapAt(single,single+1) } }
                action("Delete","trash",enabled: !selection.isEmpty && selection.count < pages.count) {
                    pages.removeAll { selection.contains($0.id) }; selection = []
                }
                action("Rotate","rotate.right",enabled: !selection.isEmpty) { rotate() }
            }
            Button { dialog = .save } label: {
                Label("Save new PDF", systemImage: "square.and.arrow.down").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 32)
            }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(pages.isEmpty)
            if let chooseTab { ReaderTabBar(tab: 2, choose: chooseTab) }
        }.padding(.horizontal, 10)
        .accessibilityHidden(dialog != nil)
        .overlay { dialogs }
        .task {
            do {
                pages = try read(cabinet.url(request.entry))
                name = (request.entry.name as NSString).deletingPathExtension + " edited"
                if request.chooseStartingPages {
                    incoming=pages; included=Set(pages.map(\.id)); dialog = .start
                } else if request.action == .extract { dialog = .extract }
                else if request.action == .add { adding = true }
            } catch { self.error = error.localizedDescription }
        }
        .fileImporter(isPresented: $adding, allowedContentTypes: [.pdf]) { result in
            do {
                let url = try result.get(), access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                incoming = try read(url); included = Set(incoming.map(\.id)); range = ""; dialog = .add
            } catch { if (error as NSError).code != NSUserCancelledError { self.error = error.localizedDescription } }
        }
        .overlay { if let saved { PDFSavedDialog(entry:saved,cabinet:cabinet) { self.saved=nil } } }
        .alert("W Reader", isPresented: Binding(get:{ error != nil },set:{ if !$0 { error=nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }

    @ViewBuilder private var dialogs: some View {
        switch dialog {
        case .extract, .add, .start:
            let isAdd = dialog == .add
            let isStart = dialog == .start
            let chooseSource = isAdd || isStart
            let source = chooseSource ? incoming : pages
            let indexes = PageRange.indexes(range, count: source.count)
            BrandDialog(title: isStart ? "Choose starting pages" : isAdd ? "Add pages from PDF" : "Extract selected pages", cancel: cancelDialog) {
                if chooseSource {
                    HStack {
                        Button("All") { included = Set(incoming.map(\.id)); range = "" }
                        Button("Clear") { included = []; range = "" }
                        Spacer(); Text("\(included.count) selected").font(.caption)
                    }
                    ScrollView { grid(incoming, picked: $included) }.frame(height: 200)
                } else { Text("Keep only these positions from the current page order.").font(.subheadline) }
                TextField("e.g. 2, 5, 10-12", text: $range).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                if !range.isEmpty && indexes == nil { Text("Enter page numbers or ascending ranges from 1 to \(source.count).").font(.caption).foregroundStyle(.red) }
                HStack {
                    Spacer(); Button("Cancel", action: cancelDialog)
                    Button {
                        if let indexes {
                            let kept = indexes.map { source[$0] }
                            if isAdd { pages += kept } else { pages = kept; selection = [] }
                        } else if chooseSource {
                            let kept=incoming.filter { included.contains($0.id) }
                            if isStart {pages=kept} else {pages += kept}
                        }
                        closeDialog()
                    } label: { Label(isStart ? "Continue" : isAdd ? "Add pages" : "Keep pages", systemImage: isAdd ? "plus" : "scissors") }
                    .disabled(indexes == nil && !(chooseSource && range.isEmpty && !included.isEmpty))
                }
            }
        case .save:
            BrandDialog(title: "Save new PDF?", cancel: closeDialog) {
                Text("Saves a new copy. Page changes may affect forms, annotations and digital signatures.").font(.subheadline)
                OutlinedDocumentField(title: "New PDF name", symbol: "doc") { TextField("New PDF name", text: $name) }
                HStack { Spacer(); Button("Cancel", action: closeDialog); Button("Save to Library") { save() }.buttonStyle(.borderedProminent).disabled(!validPDFName(name)) }
            }
        case nil: EmptyView()
        }
    }
    private func cancelDialog() { let leaving = dialog == .start;closeDialog();if leaving { dismiss() } }
    private func closeDialog() { dialog = nil; range = ""; incoming = []; included = [] }
    private func grid(_ items: [EditorPage], picked: Binding<Set<UUID>>) -> some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                PageTile(item: item, number: index + 1, selected: picked.wrappedValue.contains(item.id)) {
                    if !picked.wrappedValue.insert(item.id).inserted { picked.wrappedValue.remove(item.id) }
                    if dialog == .add || dialog == .start { range = "" }
                }
            }
        }
    }
    private func action(_ title: String,_ icon: String,enabled: Bool = true,_ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 3) { Image(systemName: icon); Text(title).font(.caption2) }
                .frame(maxWidth: .infinity,minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!enabled).accessibilityLabel(title)
    }
    private func rotate() {
        var updated = Set<UUID>()
        for i in pages.indices where selection.contains(pages[i].id) {
            guard let copy = pages[i].page.copy() as? PDFPage else { continue }
            copy.rotation = (copy.rotation + 90) % 360
            pages[i] = EditorPage(page: copy); updated.insert(pages[i].id)
        }
        selection = updated
    }
    private func read(_ url: URL) throws -> [EditorPage] {
        guard let pdf = PDFDocument(data: try Data(contentsOf: url)), !pdf.isLocked, pdf.pageCount > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return try (0..<pdf.pageCount).map { index in
            guard let copy = pdf.page(at:index)?.copy() as? PDFPage else { throw CocoaError(.fileReadCorruptFile) }
            return EditorPage(page: copy)
        }
    }
    private func save() {
        let document = PDFDocument()
        for item in pages {
            guard let page = item.page.copy() as? PDFPage else { error = "Unable to copy page."; return }
            document.insert(page, at: document.pageCount)
        }
        do { saved = try storePDF(document, name: name, in: cabinet); closeDialog() }
        catch { self.error = error.localizedDescription }
    }
}

func validPDFName(_ name: String) -> Bool {
    let value = name.trimmingCharacters(in:.whitespacesAndNewlines)
    return !value.isEmpty && value != "." && value != ".." && !value.contains("/")
}

@MainActor func storePDF(_ document: PDFDocument, name: String, in cabinet: Cabinet) throws -> Entry {
    guard validPDFName(name) else { throw CocoaError(.fileWriteInvalidFileName) }
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true)
    let trimmed = name.trimmingCharacters(in:.whitespacesAndNewlines)
    let url = folder.appending(path: trimmed.lowercased().hasSuffix(".pdf") ? trimmed : trimmed + ".pdf")
    guard document.write(to:url) else { throw CocoaError(.fileWriteUnknown) }
    return try cabinet.receive(url, save:true)
}
