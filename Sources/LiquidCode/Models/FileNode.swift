import Foundation
import UniformTypeIdentifiers

/// A lazily loaded node in the explorer tree.
@MainActor
final class FileNode: ObservableObject, Identifiable, Hashable {
    nonisolated static func == (lhs: FileNode, rhs: FileNode) -> Bool { lhs === rhs }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    let url: URL
    let isDirectory: Bool
    weak var parent: FileNode?
    @Published var children: [FileNode]?
    @Published var isExpanded = false

    nonisolated var id: URL { url }
    var name: String { url.lastPathComponent }

    static let alwaysHidden: Set<String> = [".git", ".DS_Store", ".build", ".swiftpm"]

    init(url: URL, isDirectory: Bool, parent: FileNode? = nil) {
        self.url = url.standardizedFileURL
        self.isDirectory = isDirectory
        self.parent = parent
    }

    func loadChildren(showHidden: Bool) {
        guard isDirectory else { return }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: options)) ?? []
        let previous = Dictionary(uniqueKeysWithValues: (children ?? []).map { ($0.url, $0) })
        children = items
            .filter { !FileNode.alwaysHidden.contains($0.lastPathComponent) || (showHidden && $0.lastPathComponent != ".git") }
            .map { item -> FileNode in
                let std = item.standardizedFileURL
                if let existing = previous[std] { return existing }
                let dir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                return FileNode(url: std, isDirectory: dir, parent: self)
            }
            .sorted { a, b in
                if a.isDirectory != b.isDirectory { return a.isDirectory }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    /// Reloads this node and every expanded descendant, preserving expansion state.
    func refresh(showHidden: Bool) {
        guard isDirectory, children != nil else { return }
        loadChildren(showHidden: showHidden)
        for child in children ?? [] where child.isExpanded {
            child.refresh(showHidden: showHidden)
        }
    }

    func toggle(showHidden: Bool) {
        if !isExpanded && children == nil { loadChildren(showHidden: showHidden) }
        isExpanded.toggle()
    }

    func collapseAll() {
        isExpanded = false
        children?.forEach { $0.collapseAll() }
    }

    /// Finds (expanding along the way) the node for a URL inside this subtree.
    func reveal(_ target: URL, showHidden: Bool) -> FileNode? {
        let target = target.standardizedFileURL
        if target == url { return self }
        guard isDirectory, target.path.hasPrefix(url.path + "/") else { return nil }
        if children == nil { loadChildren(showHidden: showHidden) }
        isExpanded = true
        for child in children ?? [] {
            if let found = child.reveal(target, showHidden: showHidden) { return found }
        }
        return nil
    }
}

enum FileKind {
    case text, image, video, audio, pdf, binary

    static func of(_ url: URL) -> FileKind {
        let ext = url.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "gif", "heic", "tiff", "tif", "bmp", "webp", "ico", "icns"].contains(ext) { return .image }
        if ["mp4", "mov", "m4v", "avi", "mkv", "webm"].contains(ext) { return .video }
        if ["mp3", "wav", "m4a", "aac", "flac", "aiff", "ogg"].contains(ext) { return .audio }
        if ext == "pdf" { return .pdf }
        if ext == "svg" { return .text }
        // Known code files win over system types (e.g. .ts is also "MPEG transport stream").
        if Language.detect(url: url).id != Language.plainText.id && (ext != "mts" || looksLikeText(url)) { return .text }
        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .movie) { return .video }
            if type.conforms(to: .audio) { return .audio }
            if type.conforms(to: .text) || type.conforms(to: .sourceCode) || type.conforms(to: .json) { return .text }
        }
        return looksLikeText(url) ? .text : .binary
    }

    private static func looksLikeText(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return true }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 4096)) ?? Data()
        if data.isEmpty { return true }
        if data.contains(0) { return false }
        return String(data: data, encoding: .utf8) != nil || String(data: data.dropLast(3), encoding: .utf8) != nil
    }
}
