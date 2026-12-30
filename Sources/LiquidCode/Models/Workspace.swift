import SwiftUI
import AppKit
import Combine

enum SidebarSection: String, CaseIterable, Identifiable {
    case explorer, search, sourceControl, extensions, claude
    var id: String { rawValue }
    var title: String {
        switch self {
        case .explorer: "Explorer"
        case .search: "Search"
        case .sourceControl: "Source Control"
        case .extensions: "Extensions"
        case .claude: "Claude"
        }
    }
    var symbol: String {
        switch self {
        case .explorer: "doc.on.doc"
        case .search: "magnifyingglass"
        case .sourceControl: "arrow.triangle.branch"
        case .extensions: "puzzlepiece.extension"
        case .claude: "sparkle"
        }
    }
}

enum PanelTab: String, CaseIterable, Identifiable {
    case terminal, problems, output
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum PaletteMode: Equatable {
    case files, commands, goToLine
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let isError: Bool
}

@MainActor
final class Workspace: ObservableObject {
    static let shared = Workspace()

    @Published private(set) var rootURL: URL?
    @Published private(set) var rootNode: FileNode?
    @Published var tabs: [EditorTab] = [] {
        didSet { EditorHostCache.prune(keeping: tabs.compactMap(\.document)) }
    }
    @Published var activeTabID: EditorTab.ID?
    @Published var selectedFileURL: URL?

    @Published var sidebarSection: SidebarSection = .explorer
    @Published var showSidebar = true
    @Published var showPanel = false
    @Published var panelTab: PanelTab = .terminal
    @Published var showClaudePanel = false

    @Published var paletteMode: PaletteMode?
    @Published var toast: Toast?
    @Published var outputLog: [String] = []
    @Published var showGitHubLogin = false
    @Published var showCloneSheet = false
    @Published var showPublishSheet = false
    @Published var recentFolders: [URL] = []

    let git = GitViewModel()
    let search = SearchViewModel()
    let terminals = TerminalManager()

    private var watcher: FileWatcher?
    private var fileIndex: [URL] = []
    private var fileIndexTask: Task<Void, Never>?

    private init() {
        recentFolders = (UserDefaults.standard.stringArray(forKey: "recentFolders") ?? [])
            .map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .reduce(into: [URL]()) { if !$0.contains($1) { $0.append($1) } }
        tabs = [EditorTab(.welcome)]
        activeTabID = tabs.first?.id
        if let last = recentFolders.first, UserDefaults.standard.bool(forKey: "reopenLastFolder") {
            DispatchQueue.main.async { self.openFolder(last) }
        }
    }

    // MARK: - Folders

    var projectName: String { rootURL?.lastPathComponent ?? "No Folder Opened" }

    func promptOpenFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"
        panel.message = "Choose a project folder to open in LiquidCode"
        if panel.runModal() == .OK, let url = panel.url { openFolder(url) }
    }

    func promptOpenFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { panel.urls.forEach { openFile($0) } }
    }

    func openFolder(_ url: URL) {
        let url = url.resolvingSymlinksInPath().standardizedFileURL
        guard url != rootURL else { return }
        guard confirmDiscardUnsaved() else { return }
        tabs.removeAll { $0.url != nil || $0.document != nil }
        if tabs.isEmpty { tabs = [EditorTab(.welcome)] }
        activeTabID = tabs.first?.id
        rootURL = url
        let node = FileNode(url: url, isDirectory: true)
        node.loadChildren(showHidden: AppSettings.shared.showHiddenFiles)
        node.isExpanded = true
        rootNode = node
        sidebarSection = .explorer
        showSidebar = true
        addRecent(url)
        UserDefaults.standard.set(true, forKey: "reopenLastFolder")

        watcher = FileWatcher(url: url) { [weak self] paths in
            self?.handleFileSystemChanges(paths)
        }
        git.setRoot(url)
        search.root = url
        terminals.setRoot(url)
        ClaudeChat.shared.workspaceChanged(url)
        rebuildFileIndex()
        log("Opened folder \(url.path)")
    }

    func closeFolder() {
        guard confirmDiscardUnsaved() else { return }
        rootURL = nil
        rootNode = nil
        watcher = nil
        tabs = [EditorTab(.welcome)]
        activeTabID = tabs.first?.id
        git.setRoot(nil)
        search.root = nil
        UserDefaults.standard.set(false, forKey: "reopenLastFolder")
    }

    private func addRecent(_ url: URL) {
        recentFolders.removeAll { $0 == url }
        recentFolders.insert(url, at: 0)
        recentFolders = Array(recentFolders.prefix(10))
        UserDefaults.standard.set(recentFolders.map(\.path), forKey: "recentFolders")
    }

    func refreshTree() {
        rootNode?.refresh(showHidden: AppSettings.shared.showHiddenFiles)
        rebuildFileIndex()
    }

    private func handleFileSystemChanges(_ paths: [String]) {
        let relevant = paths.filter { !$0.contains("/.git/") || $0.hasSuffix("/.git/index") || $0.hasSuffix("/.git/HEAD") }
        guard !relevant.isEmpty else { return }
        rootNode?.refresh(showHidden: AppSettings.shared.showHiddenFiles)
        for tab in tabs { tab.document?.reloadIfChangedOnDisk() }
        git.scheduleRefresh()
        if relevant.contains(where: { !$0.contains("/.git/") }) { rebuildFileIndex() }
    }

    // MARK: - File index (quick open)

    var allFiles: [URL] { fileIndex }

    private func rebuildFileIndex() {
        guard let root = rootURL else { fileIndex = []; return }
        fileIndexTask?.cancel()
        fileIndexTask = Task.detached(priority: .utility) {
            let files = Workspace.enumerateFiles(root: root, limit: 50_000)
            await MainActor.run { Workspace.shared.fileIndex = files }
        }
    }

    nonisolated static let ignoredDirectories: Set<String> = [
        ".git", "node_modules", ".build", "build", "DerivedData", "dist", ".next", "Pods",
        ".venv", "venv", "__pycache__", ".swiftpm", "target", ".gradle", ".idea", ".cache",
    ]

    nonisolated static func enumerateFiles(root: URL, limit: Int) -> [URL] {
        var result: [URL] = []
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return [] }
        for case let url as URL in e {
            if Task.isCancelled { break }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                if ignoredDirectories.contains(url.lastPathComponent) { e.skipDescendants() }
                continue
            }
            result.append(url.standardizedFileURL)
            if result.count >= limit { break }
        }
        return result
    }

    func relativePath(_ url: URL) -> String {
        guard let root = rootURL?.path else { return url.path }
        let path = url.standardizedFileURL.path
        if path.hasPrefix(root + "/") { return String(path.dropFirst(root.count + 1)) }
        return path
    }

    // MARK: - Tabs

    var activeTab: EditorTab? { tabs.first { $0.id == activeTabID } }
    var activeDocument: CodeDocument? { activeTab?.document }

    func openFile(_ url: URL, line: Int? = nil, column: Int? = nil) {
        let url = url.resolvingSymlinksInPath().standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return }
        selectedFileURL = url
        if let existing = tabs.first(where: { $0.url == url }) {
            activeTabID = existing.id
            if let line { existing.document?.textView?.goTo(line: line, column: column ?? 1) }
            return
        }
        let content: TabContent
        switch FileKind.of(url) {
        case .text: content = .code(CodeDocument(url: url))
        case .image: content = .image(url)
        case .video, .audio: content = .media(url)
        case .pdf: content = .pdf(url)
        case .binary: content = .binary(url)
        }
        let tab = EditorTab(content)
        insertTab(tab)
        if let line, let doc = tab.document {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                doc.textView?.goTo(line: line, column: column ?? 1)
            }
        }
    }

    func openSpecial(_ content: TabContent) {
        let tab = EditorTab(content)
        if let existing = tabs.first(where: { $0.identity == tab.identity }) {
            if case .diff = content, let idx = tabs.firstIndex(where: { $0.id == existing.id }) {
                tabs[idx] = tab
                activeTabID = tab.id
            } else {
                activeTabID = existing.id
            }
            return
        }
        insertTab(tab)
    }

    private func insertTab(_ tab: EditorTab) {
        // Replace an untouched Welcome tab so it doesn't pile up.
        if tabs.count == 1, case .welcome = tabs[0].content, tab.url != nil {
            tabs = [tab]
        } else if let activeIndex = tabs.firstIndex(where: { $0.id == activeTabID }) {
            tabs.insert(tab, at: activeIndex + 1)
        } else {
            tabs.append(tab)
        }
        activeTabID = tab.id
    }

    func closeTab(_ id: EditorTab.ID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs[index]
        if let doc = tab.document, doc.isDirty {
            switch askToSave(doc.url.lastPathComponent) {
            case .alertFirstButtonReturn: guard doc.save() else { return }
            case .alertSecondButtonReturn: break
            default: return
            }
        }
        tabs.remove(at: index)
        if activeTabID == id {
            activeTabID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
    }

    func closeActiveTab() {
        if let id = activeTabID { closeTab(id) }
    }

    func closeOtherTabs(_ id: EditorTab.ID) {
        for tab in tabs where tab.id != id { closeTab(tab.id) }
    }

    func closeAllTabs() {
        for tab in tabs { closeTab(tab.id) }
    }

    func moveTab(_ id: EditorTab.ID, before targetID: EditorTab.ID) {
        guard id != targetID,
              let from = tabs.firstIndex(where: { $0.id == id }),
              let to = tabs.firstIndex(where: { $0.id == targetID }) else { return }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: to)
    }

    func selectNextTab(_ delta: Int) {
        guard !tabs.isEmpty, let i = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        activeTabID = tabs[(i + delta + tabs.count) % tabs.count].id
    }

    private func askToSave(_ name: String) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes you made to \(name)?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal()
    }

    /// Returns false if the user cancelled.
    func confirmDiscardUnsaved() -> Bool {
        let dirty = tabs.compactMap(\.document).filter(\.isDirty)
        guard !dirty.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = "You have \(dirty.count) unsaved file\(dirty.count == 1 ? "" : "s")."
        alert.informativeText = dirty.map { $0.url.lastPathComponent }.joined(separator: ", ")
        alert.addButton(withTitle: "Save All")
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return dirty.allSatisfy { $0.save() }
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    func saveActive() {
        guard let doc = activeDocument else { return }
        if AppSettings.shared.formatOnSave && LanguageServices.shared.canFormat(doc) {
            Task {
                await LanguageServices.shared.format(doc, quiet: true)
                doc.save()
            }
        } else {
            doc.save()
        }
    }

    func formatActive() {
        guard let doc = activeDocument else { return }
        Task { await LanguageServices.shared.format(doc) }
    }

    func saveAll() {
        tabs.compactMap(\.document).filter(\.isDirty).forEach { $0.save() }
    }

    func didSave(_ url: URL) {
        git.scheduleRefresh()
        if let doc = tabs.compactMap(\.document).first(where: { $0.url == url }) {
            LanguageServices.shared.documentSaved(doc)
        }
    }

    func openMarkdownPreview() {
        guard let doc = activeDocument else { return }
        openSpecial(.markdownPreview(doc))
    }

    // MARK: - File operations

    func newUntitledFile(in directory: URL? = nil) {
        guard let dir = directory ?? rootURL else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Untitled.txt"
            if panel.runModal() == .OK, let url = panel.url {
                FileManager.default.createFile(atPath: url.path, contents: Data())
                openFile(url)
            }
            return
        }
        guard let name = prompt(title: "New File", message: "Enter a name for the new file", defaultValue: "") , !name.isEmpty else { return }
        createFile(named: name, in: dir)
    }

    func createFile(named name: String, in dir: URL) {
        let url = dir.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard !FileManager.default.fileExists(atPath: url.path) else {
                toastMessage("\(name) already exists", isError: true); return
            }
            FileManager.default.createFile(atPath: url.path, contents: Data())
            refreshTree()
            openFile(url)
        } catch { showError("Couldn't create file", error) }
    }

    func newFolder(in directory: URL? = nil) {
        guard let dir = directory ?? rootURL else { return }
        guard let name = prompt(title: "New Folder", message: "Enter a name for the new folder", defaultValue: ""), !name.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: dir.appendingPathComponent(name), withIntermediateDirectories: true)
            refreshTree()
        } catch { showError("Couldn't create folder", error) }
    }

    func rename(_ url: URL) {
        guard let name = prompt(title: "Rename", message: "Enter a new name", defaultValue: url.lastPathComponent),
              !name.isEmpty, name != url.lastPathComponent else { return }
        let dest = url.deletingLastPathComponent().appendingPathComponent(name)
        do {
            try FileManager.default.moveItem(at: url, to: dest)
            // Re-point open tabs to the new location.
            for (i, tab) in tabs.enumerated() where tab.url?.path.hasPrefix(url.path) == true {
                let suffix = tab.url!.path.dropFirst(url.path.count)
                let newURL = URL(fileURLWithPath: dest.path + suffix)
                let wasActive = activeTabID == tab.id
                tabs[i] = EditorTab(FileKind.of(newURL) == .text ? .code(CodeDocument(url: newURL)) : tab.content)
                if wasActive { activeTabID = tabs[i].id }
            }
            refreshTree()
        } catch { showError("Couldn't rename", error) }
    }

    func moveToTrash(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = "Move \(url.lastPathComponent) to the Trash?"
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            tabs.removeAll { $0.url?.path.hasPrefix(url.path) == true }
            if tabs.isEmpty { activeTabID = nil } else if activeTab == nil { activeTabID = tabs.last?.id }
            refreshTree()
        } catch { showError("Couldn't delete", error) }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copyPath(_ url: URL, relative: Bool) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(relative ? relativePath(url) : url.path, forType: .string)
        toastMessage("Copied path")
    }

    func revealActiveInExplorer() {
        guard let url = activeTab?.url, let root = rootNode else { return }
        _ = root.reveal(url, showHidden: AppSettings.shared.showHiddenFiles)
        selectedFileURL = url
        sidebarSection = .explorer
        showSidebar = true
    }

    private func prompt(title: String, message: String, defaultValue: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = defaultValue
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        if let dot = defaultValue.lastIndex(of: "."), dot != defaultValue.startIndex {
            DispatchQueue.main.async {
                field.currentEditor()?.selectedRange = NSRange(location: 0, length: defaultValue.distance(from: defaultValue.startIndex, to: dot))
            }
        }
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue.trimmingCharacters(in: .whitespaces) : nil
    }

    // MARK: - UI helpers

    func toggleSidebar(_ section: SidebarSection) {
        if section == .claude {
            withAnimation(.smooth) { showClaudePanel.toggle() }
            return
        }
        withAnimation(.smooth) {
            if showSidebar && sidebarSection == section {
                showSidebar = false
            } else {
                sidebarSection = section
                showSidebar = true
            }
        }
    }

    func togglePanel(_ tab: PanelTab? = nil) {
        withAnimation(.smooth) {
            if let tab, showPanel, panelTab != tab {
                panelTab = tab
            } else {
                if let tab { panelTab = tab }
                showPanel.toggle()
            }
        }
    }

    func showPalette(_ mode: PaletteMode) {
        withAnimation(.bouncy(duration: 0.3)) { paletteMode = mode }
    }

    func toastMessage(_ message: String, isError: Bool = false) {
        let t = Toast(message: message, isError: isError)
        withAnimation(.bouncy) { toast = t }
        DispatchQueue.main.asyncAfter(deadline: .now() + (isError ? 5 : 2.5)) {
            if self.toast == t { withAnimation(.smooth) { self.toast = nil } }
        }
    }

    func showError(_ title: String, _ error: Error) {
        log("ERROR: \(title): \(error.localizedDescription)")
        toastMessage("\(title): \(error.localizedDescription)", isError: true)
    }

    func log(_ line: String) {
        let stamp = Date().formatted(date: .omitted, time: .standard)
        outputLog.append("[\(stamp)] \(line)")
        #if DEBUG
        print("[\(stamp)] \(line)"); fflush(stdout)
        #endif
        if outputLog.count > 2000 { outputLog.removeFirst(outputLog.count - 2000) }
    }
}
