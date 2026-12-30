import AppKit
import Combine

/// A text file open in an editor tab. The NSTextView owns the live text; the
/// document keeps a copy for saving, dirty tracking, and Claude context.
@MainActor
final class CodeDocument: ObservableObject {
    let url: URL
    @Published private(set) var isDirty = false
    @Published var language: Language
    @Published var cursorLine = 1
    @Published var cursorColumn = 1
    @Published var selectionLength = 0
    @Published var lineEnding = "LF"

    private(set) var text: String
    private var savedText: String
    private var lastDiskModified: Date?
    weak var textView: CodeTextView?
    private var autoSaveWork: DispatchWorkItem?

    init(url: URL) {
        self.url = url
        let contents = CodeDocument.read(url)
        self.text = contents
        self.savedText = contents
        self.language = Language.detect(url: url)
        self.lineEnding = contents.contains("\r\n") ? "CRLF" : "LF"
        self.lastDiskModified = CodeDocument.modificationDate(url)
    }

    static func read(_ url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        return String(decoding: data, as: UTF8.self)
    }

    static func modificationDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    var selectedText: String {
        guard let tv = textView else { return "" }
        let range = tv.selectedRange()
        guard range.length > 0 else { return "" }
        return (tv.string as NSString).substring(with: range)
    }

    func textDidChange(_ newText: String) {
        text = newText
        LanguageServices.shared.documentChanged(self)
        let dirty = newText != savedText
        if dirty != isDirty { isDirty = dirty }
        if AppSettings.shared.autoSave && dirty {
            autoSaveWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.save() }
            autoSaveWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
        }
    }

    @discardableResult
    func save() -> Bool {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            savedText = text
            isDirty = false
            lastDiskModified = CodeDocument.modificationDate(url)
            Workspace.shared.didSave(url)
            return true
        } catch {
            Workspace.shared.showError("Couldn't save \(url.lastPathComponent)", error)
            return false
        }
    }

    /// Picks up changes made on disk by other tools (git, Claude, terminal).
    /// Local unsaved edits always win.
    func reloadIfChangedOnDisk(force: Bool = false) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let modified = CodeDocument.modificationDate(url)
        guard force || modified != lastDiskModified else { return }
        lastDiskModified = modified
        guard !isDirty else { return }
        let disk = CodeDocument.read(url)
        guard disk != text else { return }
        text = disk
        savedText = disk
        textView?.replaceAllText(disk)
    }

    func revert() {
        let disk = CodeDocument.read(url)
        text = disk
        savedText = disk
        isDirty = false
        textView?.replaceAllText(disk)
    }
}
