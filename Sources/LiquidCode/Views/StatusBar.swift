import SwiftUI

struct StatusBar: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var git: GitViewModel
    @EnvironmentObject var github: GitHubAuth
    @EnvironmentObject var extensions: ExtensionManager
    @EnvironmentObject var claude: ClaudeChat

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                if git.isRepo {
                    Menu {
                        Section("Branches") {
                            ForEach(git.branches, id: \.self) { b in
                                Button { git.checkout(b) } label: {
                                    if b == git.status.branch { Label(b, systemImage: "checkmark") } else { Text(b) }
                                }
                            }
                        }
                        if !git.remoteBranches.isEmpty {
                            Section("Remote") {
                                ForEach(git.remoteBranches, id: \.self) { b in Button(b) { git.checkout(b) } }
                            }
                        }
                        Divider()
                        Button("Create Branch…") { git.createBranch() }
                    } label: {
                        StatusItem(symbol: "arrow.triangle.branch", text: git.status.branch.isEmpty ? "—" : git.status.branch)
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .glassEffect(.clear.interactive(), in: .capsule)

                    Button { git.sync() } label: {
                        StatusItem(symbol: git.isBusy ? "arrow.triangle.2.circlepath" : "arrow.up.arrow.down",
                                   text: git.isBusy ? (git.busyLabel ?? "") : "\(git.status.behind)↓ \(git.status.ahead)↑",
                                   spinning: git.isBusy)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.interactive(), in: .capsule)
                    .help("Synchronize changes (pull, then push)")
                }

                Button { workspace.showGitHubLogin = !github.isSignedIn } label: {
                    StatusItem(symbol: "person.crop.circle", text: github.user?.login ?? "Sign in to GitHub")
                }
                .buttonStyle(.plain)
                .glassEffect(.clear.interactive(), in: .capsule)

                ProblemsStatusItem()

                Spacer()

                if let doc = workspace.activeDocument {
                    DocumentStatus(document: doc)
                }

                if extensions.isInstalled(ExtensionManager.discordID) {
                    DiscordStatusItem()
                }

                if extensions.isInstalled(ExtensionManager.claudeID) {
                    Button { workspace.toggleSidebar(.claude) } label: {
                        StatusItem(symbol: "sparkle", text: claude.isRunning ? "Claude is working…" : "Claude", spinning: false)
                            .foregroundStyle(claude.isRunning ? Color.orange : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.interactive(), in: .capsule)
                }
            }
        }
        .frame(height: 26)
    }
}

struct DocumentStatus: View {
    @ObservedObject var document: CodeDocument
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 6) {
            Button { workspace.showPalette(.goToLine) } label: {
                StatusItem(text: "Ln \(document.cursorLine), Col \(document.cursorColumn)" + (document.selectionLength > 0 ? " (\(document.selectionLength) selected)" : ""))
            }
            .buttonStyle(.plain)
            .glassEffect(.clear.interactive(), in: .capsule)

            Menu {
                ForEach([2, 4, 8], id: \.self) { n in
                    Button("Spaces: \(n)") { settings.insertSpaces = true; settings.tabSize = n }
                }
                Button("Tabs") { settings.insertSpaces = false }
            } label: {
                StatusItem(text: settings.insertSpaces ? "Spaces: \(settings.tabSize)" : "Tabs")
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .glassEffect(.clear.interactive(), in: .capsule)

            StatusItem(text: "UTF-8  \(document.lineEnding)")
                .glassEffect(.clear, in: .capsule)

            Menu {
                ForEach(Language.all) { lang in
                    Button(lang.name) {
                        document.language = lang
                        EditorHostCache.host(for: document).coordinator.rehighlight(immediate: true)
                        LanguageServices.shared.languageChanged(document)
                    }
                }
            } label: {
                HStack(spacing: 0) {
                    StatusItem(symbol: "curlybraces", text: document.language.name)
                    LanguageServerDot(document: document).padding(.trailing, 9).padding(.leading, -4)
                }
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .glassEffect(.clear.interactive(), in: .capsule)
        }
    }
}

struct StatusItem: View {
    var symbol: String? = nil
    let text: String
    var spinning = false

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .symbolEffect(.rotate, isActive: spinning)
            }
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .contentShape(.capsule)
    }
}
