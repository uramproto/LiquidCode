import SwiftUI

struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let category: String
    let shortcut: String?
    let symbol: String
    let action: @MainActor () -> Void
}

@MainActor
enum CommandRegistry {
    static func commands() -> [PaletteCommand] {
        let ws = Workspace.shared
        let git = ws.git
        let settings = AppSettings.shared
        let ext = ExtensionManager.shared
        var list: [PaletteCommand] = [
            .init(id: "file.openFolder", title: "Open Folder…", category: "File", shortcut: "⌘O", symbol: "folder") { ws.promptOpenFolder() },
            .init(id: "file.openFile", title: "Open File…", category: "File", shortcut: "⇧⌘O", symbol: "doc") { ws.promptOpenFile() },
            .init(id: "file.new", title: "New File…", category: "File", shortcut: "⌘N", symbol: "doc.badge.plus") { ws.newUntitledFile() },
            .init(id: "file.save", title: "Save", category: "File", shortcut: "⌘S", symbol: "square.and.arrow.down") { ws.saveActive() },
            .init(id: "file.saveAll", title: "Save All", category: "File", shortcut: "⌥⌘S", symbol: "square.and.arrow.down.on.square") { ws.saveAll() },
            .init(id: "file.revert", title: "Revert File", category: "File", shortcut: nil, symbol: "arrow.uturn.backward") { ws.activeDocument?.revert() },
            .init(id: "file.closeFolder", title: "Close Folder", category: "File", shortcut: nil, symbol: "folder.badge.minus") { ws.closeFolder() },
            .init(id: "file.reveal", title: "Reveal Active File in Explorer", category: "File", shortcut: nil, symbol: "scope") { ws.revealActiveInExplorer() },
            .init(id: "view.palette.files", title: "Go to File…", category: "Go", shortcut: "⌘P", symbol: "doc.text.magnifyingglass") { ws.showPalette(.files) },
            .init(id: "go.line", title: "Go to Line…", category: "Go", shortcut: "⌃G", symbol: "number") { ws.showPalette(.goToLine) },
            .init(id: "view.sidebar", title: "Toggle Sidebar", category: "View", shortcut: "⌘B", symbol: "sidebar.left") { withAnimation(.smooth) { ws.showSidebar.toggle() } },
            .init(id: "view.panel", title: "Toggle Panel", category: "View", shortcut: "⌘J", symbol: "rectangle.bottomthird.inset.filled") { ws.togglePanel() },
            .init(id: "view.terminal", title: "Toggle Terminal", category: "View", shortcut: "⌃`", symbol: "terminal") { ws.togglePanel(.terminal) },
            .init(id: "terminal.new", title: "Create New Terminal", category: "Terminal", shortcut: "⌃⇧`", symbol: "plus.rectangle") {
                ws.showPanel = true; ws.panelTab = .terminal; ws.terminals.newSession()
            },
            .init(id: "view.output", title: "Show Output", category: "View", shortcut: nil, symbol: "text.alignleft") { ws.showPanel = true; ws.panelTab = .output },
            .init(id: "view.explorer", title: "Show Explorer", category: "View", shortcut: "⇧⌘E", symbol: "doc.on.doc") { ws.sidebarSection = .explorer; ws.showSidebar = true },
            .init(id: "view.search", title: "Search: Find in Files", category: "View", shortcut: "⇧⌘F", symbol: "magnifyingglass") { ws.sidebarSection = .search; ws.showSidebar = true },
            .init(id: "view.scm", title: "Show Source Control", category: "View", shortcut: "⌃⇧G", symbol: "arrow.triangle.branch") { ws.sidebarSection = .sourceControl; ws.showSidebar = true },
            .init(id: "view.extensions", title: "Show Extensions", category: "View", shortcut: "⇧⌘X", symbol: "puzzlepiece.extension") { ws.sidebarSection = .extensions; ws.showSidebar = true },
            .init(id: "view.wrap", title: "Toggle Word Wrap", category: "View", shortcut: "⌥Z", symbol: "arrow.turn.down.left") { settings.wordWrap.toggle() },
            .init(id: "view.zoomIn", title: "Increase Font Size", category: "View", shortcut: "⌘+", symbol: "textformat.size.larger") { settings.fontSize = min(32, settings.fontSize + 1) },
            .init(id: "view.zoomOut", title: "Decrease Font Size", category: "View", shortcut: "⌘-", symbol: "textformat.size.smaller") { settings.fontSize = max(8, settings.fontSize - 1) },
            .init(id: "view.settings", title: "Open Settings", category: "Preferences", shortcut: "⌘,", symbol: "gearshape") { ws.openSpecial(.settings) },
            .init(id: "view.welcome", title: "Show Welcome", category: "Help", shortcut: nil, symbol: "sparkles") { ws.openSpecial(.welcome) },
            .init(id: "pref.dark", title: "Appearance: Dark", category: "Preferences", shortcut: nil, symbol: "moon") { settings.appearance = .dark },
            .init(id: "pref.light", title: "Appearance: Light", category: "Preferences", shortcut: nil, symbol: "sun.max") { settings.appearance = .light },
            .init(id: "pref.system", title: "Appearance: Match System", category: "Preferences", shortcut: nil, symbol: "circle.lefthalf.filled") { settings.appearance = .system },
            .init(id: "edit.comment", title: "Toggle Line Comment", category: "Edit", shortcut: "⌘/", symbol: "number") { ws.activeDocument?.textView?.toggleComment(nil) },
            .init(id: "edit.indent", title: "Indent Lines", category: "Edit", shortcut: "⌘]", symbol: "increase.indent") { ws.activeDocument?.textView?.shiftLines(indent: true) },
            .init(id: "edit.outdent", title: "Outdent Lines", category: "Edit", shortcut: "⌘[", symbol: "decrease.indent") { ws.activeDocument?.textView?.shiftLines(indent: false) },
            .init(id: "edit.duplicate", title: "Duplicate Line", category: "Edit", shortcut: "⇧⌥↓", symbol: "plus.square.on.square") { ws.activeDocument?.textView?.duplicateLines() },
            .init(id: "edit.deleteLine", title: "Delete Line", category: "Edit", shortcut: "⇧⌘K", symbol: "minus.square") { ws.activeDocument?.textView?.deleteLines() },
            .init(id: "edit.format", title: "Format Document", category: "Edit", shortcut: "⇧⌥F", symbol: "wand.and.sparkles") { ws.formatActive() },
            .init(id: "view.problems", title: "Show Problems", category: "View", shortcut: "⇧⌘M", symbol: "exclamationmark.triangle") {
                ws.showPanel = true; ws.panelTab = .problems
            },
            .init(id: "lsp.restart", title: "Restart Language Servers", category: "Languages", shortcut: nil, symbol: "arrow.clockwise") { LanguageServices.shared.restartAll() },
            .init(id: "lsp.settings", title: "Language Support Settings", category: "Languages", shortcut: nil, symbol: "chevron.left.forwardslash.chevron.right") { ws.openSpecial(.settings) },
            .init(id: "pref.formatOnSave", title: settings.formatOnSave ? "Disable Format on Save" : "Enable Format on Save", category: "Preferences", shortcut: nil, symbol: "wand.and.sparkles") {
                settings.formatOnSave.toggle()
            },
            .init(id: "git.commit", title: "Git: Commit", category: "Git", shortcut: nil, symbol: "checkmark.circle") { ws.sidebarSection = .sourceControl; ws.showSidebar = true; git.commit() },
            .init(id: "git.commitPush", title: "Git: Commit & Push", category: "Git", shortcut: nil, symbol: "arrow.up.circle") { git.commit(andPush: true) },
            .init(id: "git.push", title: "Git: Push", category: "Git", shortcut: nil, symbol: "arrow.up") { git.push() },
            .init(id: "git.pull", title: "Git: Pull", category: "Git", shortcut: nil, symbol: "arrow.down") { git.pull() },
            .init(id: "git.sync", title: "Git: Sync", category: "Git", shortcut: nil, symbol: "arrow.triangle.2.circlepath") { git.sync() },
            .init(id: "git.fetch", title: "Git: Fetch", category: "Git", shortcut: nil, symbol: "arrow.down.to.line") { git.fetch() },
            .init(id: "git.stageAll", title: "Git: Stage All Changes", category: "Git", shortcut: nil, symbol: "plus.circle") { git.stageAll() },
            .init(id: "git.branch", title: "Git: Create Branch…", category: "Git", shortcut: nil, symbol: "arrow.triangle.branch") { git.createBranch() },
            .init(id: "git.init", title: "Git: Initialize Repository", category: "Git", shortcut: nil, symbol: "plus.square.dashed") { git.initRepository() },
            .init(id: "git.clone", title: "Git: Clone…", category: "Git", shortcut: nil, symbol: "arrow.down.circle") { ws.showCloneSheet = true },
            .init(id: "git.publish", title: "GitHub: Publish to GitHub…", category: "GitHub", shortcut: nil, symbol: "icloud.and.arrow.up") { ws.showPublishSheet = true },
            .init(id: "github.signin", title: GitHubAuth.shared.isSignedIn ? "GitHub: Sign Out" : "GitHub: Sign In…", category: "GitHub", shortcut: nil, symbol: "person.badge.key") {
                if GitHubAuth.shared.isSignedIn { GitHubAuth.shared.signOut() } else { ws.showGitHubLogin = true }
            },
        ]
        if ext.isInstalled(ExtensionManager.claudeID) {
            list += [
                .init(id: "claude.toggle", title: "Claude: Toggle Panel", category: "Claude", shortcut: "⇧⌘L", symbol: "sparkle") { ws.toggleSidebar(.claude) },
                .init(id: "claude.ask", title: "Claude: Ask About Selection", category: "Claude", shortcut: nil, symbol: "text.bubble") { ClaudeChat.shared.askAboutSelection() },
                .init(id: "claude.new", title: "Claude: New Conversation", category: "Claude", shortcut: nil, symbol: "plus.bubble") {
                    ClaudeChat.shared.newChat(); ws.showClaudePanel = true
                },
            ]
        } else {
            list.append(.init(id: "claude.install", title: "Extensions: Install Claude", category: "Extensions", shortcut: nil, symbol: "sparkle") {
                ws.openSpecial(.extensionDetail(ExtensionManager.claudeID))
            })
        }
        if ext.isInstalled(ExtensionManager.markdownID) {
            list.append(.init(id: "md.preview", title: "Markdown: Open Preview", category: "Markdown", shortcut: "⇧⌘V", symbol: "eye") { ws.openMarkdownPreview() })
        }
        return list
    }
}

/// Subsequence fuzzy match. Returns nil if no match; higher score is better.
func fuzzyScore(_ query: String, _ candidate: String) -> Int? {
    guard !query.isEmpty else { return 0 }
    let q = Array(query.lowercased()), c = Array(candidate.lowercased())
    var qi = 0, score = 0, streak = 0, last = -2
    for (i, ch) in c.enumerated() where qi < q.count {
        if ch == q[qi] {
            streak = (i == last + 1) ? streak + 1 : 1
            score += 1 + streak * 2
            if i == 0 || "/._- ".contains(c[i - 1]) { score += 6 }
            last = i
            qi += 1
        }
    }
    return qi == q.count ? score - c.count / 8 : nil
}

struct CommandPalette: View {
    let mode: PaletteMode
    @EnvironmentObject var workspace: Workspace
    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    private enum Item: Identifiable {
        case file(URL, Int)
        case command(PaletteCommand, Int)
        var id: String {
            switch self {
            case .file(let u, _): u.path
            case .command(let c, _): c.id
            }
        }
    }

    private var effectiveMode: PaletteMode {
        if query.hasPrefix(">") { return .commands }
        if query.hasPrefix(":") { return .goToLine }
        return mode == .goToLine && !query.isEmpty && Int(query) == nil ? .files : mode
    }

    private var searchText: String {
        (query.hasPrefix(">") || query.hasPrefix(":")) ? String(query.dropFirst()).trimmingCharacters(in: .whitespaces) : query
    }

    private var items: [Item] {
        switch effectiveMode {
        case .files:
            let q = searchText.replacingOccurrences(of: " ", with: "")
            if q.isEmpty {
                let recent = workspace.tabs.compactMap(\.url)
                let rest = workspace.allFiles.filter { !recent.contains($0) }.prefix(50)
                return (recent + rest).map { .file($0, 0) }
            }
            return workspace.allFiles
                .compactMap { url -> Item? in
                    let rel = workspace.relativePath(url)
                    guard let s = fuzzyScore(q, rel) else { return nil }
                    let nameBonus = fuzzyScore(q, url.lastPathComponent).map { $0 * 2 } ?? 0
                    return .file(url, s + nameBonus)
                }
                .sorted { a, b in
                    if case .file(_, let sa) = a, case .file(_, let sb) = b { return sa > sb }
                    return false
                }
                .prefix(80).map { $0 }
        case .commands:
            let all = CommandRegistry.commands()
            if searchText.isEmpty { return all.map { .command($0, 0) } }
            return all.compactMap { c in fuzzyScore(searchText, "\(c.category): \(c.title)").map { .command(c, $0) } }
                .sorted { a, b in
                    if case .command(_, let sa) = a, case .command(_, let sb) = b { return sa > sb }
                    return false
                }
        case .goToLine:
            return []
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: effectiveMode == .commands ? "chevron.right.2" : effectiveMode == .goToLine ? "number" : "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 14, weight: .semibold))
                    TextField(placeholder, text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 16))
                        .focused($focused)
                        .onSubmit(run)
                        .onKeyPress(.downArrow) { move(1); return .handled }
                        .onKeyPress(.upArrow) { move(-1); return .handled }
                        .onKeyPress(.escape) { close(); return .handled }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                if effectiveMode == .goToLine {
                    Text(goToLineHint)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 14)
                } else {
                    Divider().opacity(0.4)
                    let list = items
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                                    row(item, selected: index == selection)
                                        .id(index)
                                        .onTapGesture { selection = index; run() }
                                }
                                if list.isEmpty {
                                    Text(workspace.rootURL == nil && effectiveMode == .files ? "Open a folder to search files. Type > for commands." : "No matching results")
                                        .font(.system(size: 12.5)).foregroundStyle(.secondary).padding(14)
                                }
                            }
                            .padding(6)
                        }
                        .frame(maxHeight: 380)
                        .onChange(of: selection) { _, s in proxy.scrollTo(s) }
                    }
                }
            }
            .frame(width: 620)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
            .shadow(color: .black.opacity(0.25), radius: 30, y: 12)
            .padding(.top, 50)
        }
        .onAppear {
            query = mode == .commands ? ">" : mode == .goToLine ? ":" : ""
            focused = true
        }
        .onChange(of: query) { selection = 0 }
    }

    private var placeholder: String {
        switch effectiveMode {
        case .files: "Search files by name (type > for commands, : for line)"
        case .commands: "Type a command"
        case .goToLine: "Go to line"
        }
    }

    private var goToLineHint: String {
        guard let doc = workspace.activeDocument else { return "Open a text file first." }
        let total = doc.text.components(separatedBy: "\n").count
        if let n = Int(searchText) { return "Go to line \(n) of \(total)." }
        return "Current line: \(doc.cursorLine). Type a line number between 1 and \(total)."
    }

    @ViewBuilder
    private func row(_ item: Item, selected: Bool) -> some View {
        HStack(spacing: 10) {
            switch item {
            case .file(let url, _):
                Image(systemName: FileIcons.symbol(for: url)).foregroundStyle(.secondary).frame(width: 18)
                Text(url.lastPathComponent).font(.system(size: 13))
                Text(workspace.relativePath(url.deletingLastPathComponent()))
                    .font(.system(size: 11.5)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                Spacer()
            case .command(let c, _):
                Image(systemName: c.symbol).foregroundStyle(.secondary).frame(width: 18)
                Text("\(Text(c.category + ": ").foregroundStyle(.secondary))\(c.title)").font(.system(size: 13))
                Spacer()
                if let s = c.shortcut {
                    Text(s).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .glassEffect(.clear, in: .capsule)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .glassChip(selected: selected, cornerRadius: 9)
        .contentShape(.rect)
    }

    private func move(_ d: Int) {
        let n = items.count
        guard n > 0 else { return }
        selection = (selection + d + n) % n
    }

    private func run() {
        if effectiveMode == .goToLine {
            if let n = Int(searchText) {
                close()
                workspace.activeDocument?.textView?.goTo(line: n)
            }
            return
        }
        let list = items
        guard list.indices.contains(selection) else { return }
        close()
        switch list[selection] {
        case .file(let url, _): workspace.openFile(url)
        case .command(let c, _): DispatchQueue.main.async { c.action() }
        }
    }

    private func close() {
        withAnimation(.smooth(duration: 0.2)) { workspace.paletteMode = nil }
    }
}
