import Foundation
import UniformTypeIdentifiers

struct Entry: Codable, Identifiable, Hashable {
    let id: UUID
    var source: String
    var name: String
    let ext: String
    var recent: Date?
    var saved: Bool
    var favorite = false
    var category = "Uncategorized"
    var tags = ""
    var page = 0
}

@MainActor
final class Cabinet: ObservableObject {
    static let extensions = ["pdf","docx","xlsx","txt","csv","pptx","epub","rtf","odt","jpg","jpeg","png","webp"]
    static let types = extensions.compactMap { UTType(filenameExtension: $0) }
    @Published private(set) var entries: [Entry] = []
    @Published var error: String?
    private let root: URL
    private let index: URL

    init() {
        root = URL.applicationSupportDirectory.appending(path: "WReader")
        index = root.appending(path: "Library.json")
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: index.path) {
                entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: index))
            }
        } catch { self.error = error.localizedDescription }
    }

    func url(_ e: Entry) -> URL { root.appending(path: e.id.uuidString).appending(path: "document." + e.ext) }
    func namedCopy(_ entry: Entry) throws -> URL {
        let folder=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let destination=folder.appending(path:(entry.name as NSString).lastPathComponent)
        do {try FileManager.default.copyItem(at:url(entry),to:destination);return destination}
        catch {try? FileManager.default.removeItem(at:folder);throw error}
    }
    func commit(_ items: [Entry]) throws {
        try JSONEncoder().encode(items).write(to: index, options: .atomic)
        entries = items
    }
    func edit(_ id: UUID, _ change: (inout Entry) -> Void) {
        var list = entries
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[i])
        do { try commit(list) } catch { self.error = error.localizedDescription }
    }
    func cleanRecent(days: Int, clear: Bool = false) {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        var list = entries
        for i in list.indices where list[i].recent.map({ clear || $0 < cutoff }) == true {
            list[i].recent = nil
            if clear { list[i].page = 0 }
        }
        let removed = list.filter { !$0.saved && !$0.favorite && $0.recent == nil }
        list.removeAll { !$0.saved && !$0.favorite && $0.recent == nil }
        guard list != entries else { return }
        do {
            try commit(list)
            for entry in removed { try? FileManager.default.removeItem(at: url(entry).deletingLastPathComponent()) }
        } catch { self.error = error.localizedDescription }
    }
    func receive(_ source: URL, save: Bool, replacing original: Entry? = nil) throws -> Entry {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else { throw CocoaError(.fileReadUnsupportedScheme) }
        let identity = source.standardizedFileURL.absoluteString
        if let original, original.ext != ext { throw CocoaError(.fileReadUnsupportedScheme) }
        if let original, entries.contains(where: { $0.source == identity && $0.id != original.id }) {
            throw CocoaError(.fileWriteFileExists)
        }
        var e = original ?? entries.first { $0.source == identity } ?? Entry(id: UUID(), source: identity,
            name: source.lastPathComponent, ext: ext, recent: nil, saved: false)
        e.source = identity
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { file in
            result = Result {
                guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 128*1024*1024 else {
                    throw CocoaError(.fileReadTooLarge)
                }
                return try Data(contentsOf: file, options: .mappedIfSafe)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        let bytes = try result.get()
        let destination = url(e)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let backup = destination.deletingLastPathComponent().appending(path: UUID().uuidString)
        let changingLink = original != nil && FileManager.default.fileExists(atPath: destination.path)
        if changingLink { try FileManager.default.copyItem(at: destination, to: backup) }
        defer { if changingLink { try? FileManager.default.removeItem(at: backup) } }
        try bytes.write(to: destination, options: .atomic)
        e.saved = e.saved || save
        e.recent = Date()
        do { try commit([e] + entries.filter { $0.id != e.id }) }
        catch {
            if changingLink { _ = try FileManager.default.replaceItemAt(destination, withItemAt: backup) }
            throw error
        }
        return e
    }
}

