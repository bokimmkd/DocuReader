import SwiftUI
import PDFKit

struct DocumentMenuAnchor: PreferenceKey {
    static var defaultValue: [UUID: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [UUID: Anchor<CGRect>], nextValue: () -> [UUID: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

enum DocumentAction: String, Identifiable {
    case select = "Select", share = "Share file", sign = "Sign PDF", tools = "PDF tools"
    case book = "Book mode", rename = "Rename", tags = "Category & tags", locate = "Locate file"
    case device = "Save to device", convert = "Convert to PDF"
    case save = "Save to Library", remove = "Remove from Library"
    case protect = "Share with password", add = "Add pages", delete = "Delete pages"
    case extract = "Extract pages", organize = "Organize pages", stamp = "Stamp PDF"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .select: "checkmark.square.fill"
        case .share: "square.and.arrow.up"
        case .sign: "signature"
        case .tools: "wrench.fill"
        case .book: "book.fill"
        case .rename: "pencil.line"
        case .tags: "tag.fill"
        case .locate: "folder"
        case .device: "square.and.arrow.down"
        case .convert: "doc.badge.arrow.up"
        case .save: "arrow.down.to.line"
        case .remove, .delete: "trash"
        case .protect: "lock.fill"
        case .add: "plus.square.fill"
        case .extract: "scissors"
        case .organize: "rectangle.3.group.fill"
        case .stamp: "seal"
        }
    }
    static func items(for entry: Entry, submenu: Bool) -> [Self] {
        if submenu { return [.protect, .add, .delete, .extract, .organize, .stamp] }
        var result: [Self] = [.select, .share]
        if entry.ext == "pdf" { result += [.sign, .tools] }
        if ["pdf","epub","txt"].contains(entry.ext) { result.append(.book) }
        result += [.rename, .tags]
        if !entry.saved { result.append(.save) }
        result.append(.device)
        if entry.ext != "pdf" { result.append(.convert) }
        result.append(.locate)
        if entry.saved { result.append(.remove) }
        return result
    }
}

struct DocumentActionPopup: View {
    let items: [DocumentAction]
    let anchor: CGRect
    let available: CGSize
    let dismiss: () -> Void
    let perform: (DocumentAction) -> Void
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 39
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let width = min(available.width - 16, max(236, rowHeight * 6.1))
        let height = min(CGFloat(items.count) * rowHeight + 9, max(1, available.height - 16))
        let x = max(8, min(available.width - width - 8, anchor.maxX - width))
        let y = max(8, min(available.height - height - 8, anchor.minY))
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture(perform: dismiss)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        if item == .remove { Divider() }
                        Button { perform(item) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol).frame(width: 20).foregroundStyle(item == .remove ? Color.red : .blue)
                                Text(item.rawValue).font(.callout).layoutPriority(1).foregroundStyle(item == .remove ? Color.red : .primary)
                                Spacer(minLength: 0)
                                if item == .tools { Image(systemName: "chevron.right").font(.caption) }
                            }.padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:rowHeight,alignment:.leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical,4)
            }.scrollBounceBehavior(.basedOnSize)
                .frame(width: width, height: height)
                .background(scheme == .dark ? Color(uiColor:.secondarySystemBackground) : Color(red:0.95,green:0.97,blue:0.99), in: RoundedRectangle(cornerRadius:5))
                .shadow(radius:4,y:2).offset(x:x,y:y)
        }.accessibilityAction(.escape, dismiss)
    }
}

struct OutlinedDocumentField<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            content
        }.padding(.horizontal,14).frame(minHeight:52)
            .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.secondary.opacity(0.65)))
            .overlay(alignment:.topLeading) {
                Text(title).font(.caption).foregroundStyle(.secondary).padding(.horizontal,4)
                    .background(Color(uiColor:.systemBackground)).offset(x:10,y:-8)
            }.padding(.top,6)
    }
}

struct FormatChip: View {
    let title: String
    var selected = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium)).padding(.horizontal,14).frame(minHeight:32)
                .background(selected ? Color.blue.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(selected ? .clear : Color.secondary, lineWidth:0.9))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

enum PDFSharing {
    static func export(_ source: URL, name: String, password: String) throws -> URL {
        guard !password.isEmpty, let document = PDFDocument(url: source), !document.isLocked else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output = folder.appending(path: (name as NSString).lastPathComponent)
        guard document.write(to: output, withOptions: [.userPasswordOption: password, .ownerPasswordOption: UUID().uuidString]),
              let check = PDFDocument(url: output), check.isLocked, check.unlock(withPassword: password) else {
            try? FileManager.default.removeItem(at: folder)
            throw CocoaError(.fileWriteUnknown)
        }
        return output
    }
}
