import SwiftUI
import UniformTypeIdentifiers

struct DeviceFile {
    let source: URL
    let name: String

    func destination(in folder: URL) throws -> URL {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.contains("\0") else { throw CocoaError(.fileWriteInvalidFileName) }
        return folder.appendingPathComponent(name, isDirectory: false)
    }

    func copy(to folder: URL, keepBoth: Bool) throws -> String {
        let target = try destination(in: folder)
        let manager = FileManager.default
        let temporary = folder.appendingPathComponent(".\(UUID().uuidString).partial")
        defer { try? manager.removeItem(at: temporary) }
        try manager.copyItem(at: source, to: temporary)
        let stem = (name as NSString).deletingPathExtension
        let suffix = target.pathExtension.isEmpty ? "" : "." + target.pathExtension
        var index = 0
        while true {
            let url = index == 0 ? target : folder.appendingPathComponent("\(stem) (\(index))\(suffix)")
            do {
                try manager.moveItem(at: temporary, to: url)
                return url.lastPathComponent
            } catch CocoaError.fileWriteFileExists where keepBoth {
                index += 1
            }
        }
    }
}

struct DeviceExport: ViewModifier {
    @Binding var entries: [Entry]
    let cabinet: Cabinet
    @State private var folder: URL?
    @State private var conflicts = false
    @State private var working = false
    @State private var report: String?

    func body(content: Content) -> some View {
        content
            .disabled(working)
            .overlay { if working { ProgressView("Saving…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
                do {
                    guard let selected = try result.get().first else { reset(); return }
                    folder = selected
                    run(keepBoth: false)
                } catch { reset(); report = error.localizedDescription }
            } onCancellation: { reset() }
            .onChange(of: entries) { _, files in
                if !files.isEmpty { choosing = true }
            }
            .alert("Files already exist", isPresented: $conflicts) {
                Button("Keep both") { run(keepBoth: true) }
                Button("Cancel", role: .cancel) { reset() }
            } message: {
                Text("Save numbered copies for matching names? Existing files will be kept.")
            }
            .alert("Save to device", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
                Button("OK") { report = nil }
            } message: { Text(report ?? "") }
    }

    @State private var choosing = false

    private func reset() {
        entries = []
        folder = nil
    }

    @MainActor private func run(keepBoth: Bool) {
        guard let folder else { return }
        let files = entries.map { DeviceFile(source: cabinet.url($0), name: $0.name) }
        working = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> String? in
                let access = folder.startAccessingSecurityScopedResource()
                defer { if access { folder.stopAccessingSecurityScopedResource() } }
                if !keepBoth {
                    var names = Set<String>()
                    for file in files {
                        guard let target = try? file.destination(in: folder) else { continue }
                        if !names.insert(file.name.lowercased()).inserted || FileManager.default.fileExists(atPath: target.path) {
                            return nil
                        }
                    }
                }
                var saved = [String]()
                var failures = [String]()
                for file in files {
                    do { saved.append(try file.copy(to: folder, keepBoth: keepBoth)) }
                    catch { failures.append("\(file.name) — \(error.localizedDescription)") }
                }
                var lines = ["Saved \(saved.count) of \(files.count) in \(folder.lastPathComponent)."]
                if !failures.isEmpty { lines += ["Failed"] + failures }
                return (lines + saved).joined(separator: "\n")
            }.value
            working = false
            if let result {
                reset()
                report = result
            } else { conflicts = true }
        }
    }
}
