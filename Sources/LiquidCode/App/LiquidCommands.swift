import SwiftUI

struct LiquidCommands: Commands {
    @ObservedObject var workspace: Workspace
    @ObservedObject var settings: AppSettings

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { workspace.openSpecial(.settings) }
                .keyboardShortcut(",", modifiers: .command)
        }

        CommandGroup(replacing: .newItem) {
            Button("New File…") { workspace.newUntitledFile() }
                .keyboardShortcut("n", modifiers: .command)
            Divider()
            Button("Open Folder…") { workspace.promptOpenFolder() }
                .keyboardShortcut("o", modifiers: .command)
            Button("Open File…") { workspace.promptOpenFile() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Menu("Open Recent") {
                ForEach(workspace.recentFolders, id: \.self) { url in
                    Button(url.lastPathComponent) { workspace.openFolder(url) }
                }
            }
            Button("Clone Repository…") { workspace.showCloneSheet = true }
            Divider()
            Button("Close Folder") { workspace.closeFolder() }
                .disabled(workspace.rootURL == nil)
        }

        CommandGroup(replacing: .saveItem) {
            Button("Save") { workspace.saveActive() }
                .keyboardShortcut("s", modifiers: .command)
            Button("Save All") { workspace.saveAll() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Divider()
            Button("Close Tab") { workspace.closeActiveTab() }
                .keyboardShortcut("w", modifiers: .command)
            Button("Close All Tabs") { workspace.closeAllTabs() }
                .keyboardShortcut("w", modifiers: [.command, .option])
        }

        CommandGroup(after: .textEditing) {
            Divider()
            Button("Toggle Line Comment") { workspace.activeDocument?.textView?.toggleComment(nil) }
                .keyboardShortcut("/", modifiers: .command)
            Button("Indent Lines") { workspace.activeDocument?.textView?.shiftLines(indent: true) }
                .keyboardShortcut("]", modifiers: .command)
            Button("Outdent Lines") { workspace.activeDocument?.textView?.shiftLines(indent: false) }
                .keyboardShortcut("[", modifiers: .command)
            Button("Go to Line…") { workspace.showPalette(.goToLine) }
                .keyboardShortcut("g", modifiers: .control)
            Divider()
            Button("Format Document") { workspace.formatActive() }
                .keyboardShortcut("f", modifiers: [.shift, .option])
            Button("Show Problems") { workspace.togglePanel(.problems) }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            Button("Restart Language Servers") { LanguageServices.shared.restartAll() }
        }

        CommandMenu("Go") {
            Button("Go to File…") { workspace.showPalette(.files) }
                .keyboardShortcut("p", modifiers: .command)
            Button("Command Palette…") { workspace.showPalette(.commands) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Divider()
            Button("Next Tab") { workspace.selectNextTab(1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Previous Tab") { workspace.selectNextTab(-1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
        }

        CommandGroup(before: .sidebar) {
            Button("Explorer") { workspace.toggleSidebar(.explorer) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Search") { workspace.sidebarSection = .search; workspace.showSidebar = true }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Button("Source Control") { workspace.toggleSidebar(.sourceControl) }
                .keyboardShortcut("g", modifiers: [.control, .shift])
            Button("Extensions") { workspace.toggleSidebar(.extensions) }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Claude") { workspace.toggleSidebar(.claude) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!ExtensionManager.shared.isInstalled(ExtensionManager.claudeID))
            Divider()
            Button("Toggle Sidebar") { withAnimation(.smooth) { workspace.showSidebar.toggle() } }
                .keyboardShortcut("b", modifiers: .command)
            Button("Toggle Panel") { workspace.togglePanel() }
                .keyboardShortcut("j", modifiers: .command)
            Button("Terminal") { workspace.togglePanel(.terminal) }
                .keyboardShortcut("`", modifiers: .control)
            Button("New Terminal") {
                workspace.showPanel = true
                workspace.panelTab = .terminal
                workspace.terminals.newSession()
            }
            .keyboardShortcut("`", modifiers: [.control, .shift])
            Divider()
            Button("Toggle Word Wrap") { settings.wordWrap.toggle() }
                .keyboardShortcut("z", modifiers: .option)
            Button("Markdown Preview") { workspace.openMarkdownPreview() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(!ExtensionManager.shared.isInstalled(ExtensionManager.markdownID))
            Button("Zoom In") { settings.fontSize = min(32, settings.fontSize + 1) }
                .keyboardShortcut("=", modifiers: .command)
            Button("Zoom Out") { settings.fontSize = max(8, settings.fontSize - 1) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Reset Zoom") { settings.fontSize = 13 }
                .keyboardShortcut("0", modifiers: .command)
            Divider()
        }

        CommandMenu("Git") {
            Button("Commit") { workspace.git.commit() }
            Button("Commit & Push") { workspace.git.commit(andPush: true) }
            Divider()
            Button("Pull") { workspace.git.pull() }
            Button("Push") { workspace.git.push() }
            Button("Sync") { workspace.git.sync() }
            Button("Fetch") { workspace.git.fetch() }
            Divider()
            Button("Create Branch…") { workspace.git.createBranch() }
            Button("Initialize Repository") { workspace.git.initRepository() }
            Button("Publish to GitHub…") { workspace.showPublishSheet = true }
            Divider()
            Button(GitHubAuth.shared.isSignedIn ? "Sign Out of GitHub" : "Sign in to GitHub…") {
                if GitHubAuth.shared.isSignedIn { GitHubAuth.shared.signOut() } else { workspace.showGitHubLogin = true }
            }
        }

        TextEditingCommands()
    }
}
