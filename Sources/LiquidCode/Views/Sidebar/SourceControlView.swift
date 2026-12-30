import SwiftUI

struct SourceControlView: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var git: GitViewModel
    @EnvironmentObject var github: GitHubAuth
    @AppStorage("scm.showCommits") private var showCommits = true

    var body: some View {
        SidebarTitle(title: "Source Control") {
            if git.isRepo {
                RowIconButton(symbol: "arrow.clockwise", help: "Refresh") { git.refresh() }
                RowIconButton(symbol: "arrow.down", help: "Pull") { git.pull() }
                RowIconButton(symbol: "arrow.up", help: "Push") { git.push() }
                Menu {
                    Button("Fetch") { git.fetch() }
                    Button("Pull") { git.pull() }
                    Button("Push") { git.push() }
                    Button("Sync (Pull then Push)") { git.sync() }
                    Divider()
                    Button("Stage All Changes") { git.stageAll() }
                    Button("Unstage All Changes") { git.unstageAll() }
                    Divider()
                    Button("Create Branch…") { git.createBranch() }
                    if !git.hasRemote { Button("Publish to GitHub…") { workspace.showPublishSheet = true } }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 11, weight: .semibold)).frame(width: 20, height: 20)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
        }

        if workspace.rootURL == nil {
            VStack(spacing: 12) {
                Text("Open a folder or clone a repository to use Git.")
                    .font(.system(size: 12.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { workspace.promptOpenFolder() } label: { Text("Open Folder").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).controlSize(.large)
                Button { workspace.showCloneSheet = true } label: { Text("Clone Repository").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass).controlSize(.large)
                Spacer()
            }
            .padding(16)
        } else if !git.isRepo {
            VStack(spacing: 12) {
                Text("This folder isn't a Git repository yet.")
                    .font(.system(size: 12.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { git.initRepository() } label: { Label("Initialize Repository", systemImage: "plus.circle").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).controlSize(.large)
                Button { workspace.showPublishSheet = true } label: { Label("Publish to GitHub", systemImage: "icloud.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass).controlSize(.large)
                Spacer()
            }
            .padding(16)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !github.isSignedIn {
                        SignInBanner()
                    }
                    CommitBox()
                    if !git.hasRemote {
                        Button { workspace.showPublishSheet = true } label: {
                            Label("Publish Branch to GitHub", systemImage: "icloud.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    } else if git.status.ahead > 0 || git.status.behind > 0 {
                        Button { git.sync() } label: {
                            Label("Sync Changes \(git.status.behind)↓ \(git.status.ahead)↑", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }

                    if !git.status.staged.isEmpty {
                        ChangesSection(title: "Staged Changes", changes: git.status.staged)
                    }
                    ChangesSection(title: "Changes", changes: git.status.unstaged)

                    Button { withAnimation(.smooth) { showCommits.toggle() } } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(showCommits ? 90 : 0))
                            Text("COMMITS").font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 6)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if showCommits {
                        VStack(spacing: 1) {
                            ForEach(git.commits) { c in CommitRow(commit: c) }
                            if git.commits.isEmpty {
                                Text("No commits yet").font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 8)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
    }
}

struct SignInBanner: View {
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.badge.key").font(.system(size: 18)).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sign in to GitHub").font(.system(size: 12.5, weight: .semibold))
                Text("Push, pull, clone and publish with one click.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Sign In") { workspace.showGitHubLogin = true }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
        }
        .padding(10)
        .glassEffect(.regular.tint(.accentColor.opacity(0.12)), in: .rect(cornerRadius: 14))
    }
}

struct CommitBox: View {
    @EnvironmentObject var git: GitViewModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                if git.commitMessage.isEmpty {
                    Text("Message (⌘↩ to commit on “\(git.status.branch)”)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $git.commitMessage)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .focused($focused)
                    .frame(minHeight: 38, maxHeight: 120)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .glassEffect(.clear.interactive(), in: .rect(cornerRadius: 12))

            HStack(spacing: 6) {
                Button { git.commit() } label: {
                    Label(git.status.staged.isEmpty && git.changeCount > 0 ? "Commit All" : "Commit", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(git.isBusy)

                Menu {
                    Button("Commit") { git.commit() }
                    Button("Commit & Push") { git.commit(andPush: true) }
                    Button("Commit & Sync") {
                        git.commit(andPush: false)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { git.sync() }
                    }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                }
                .menuStyle(.button)
                .buttonStyle(.glassProminent)
                .menuIndicator(.hidden)
                .controlSize(.large)
                .fixedSize()
            }
            if let busy = git.busyLabel {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(busy + "…").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }
}

struct ChangesSection: View {
    let title: String
    let changes: [GitChange]
    @EnvironmentObject var git: GitViewModel
    @State private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Button { withAnimation(.smooth) { expanded.toggle() } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(expanded ? 90 : 0))
                        Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if let first = changes.first {
                    if first.staged {
                        RowIconButton(symbol: "minus", help: "Unstage All") { git.unstage(changes) }
                    } else {
                        RowIconButton(symbol: "arrow.uturn.backward", help: "Discard All") { git.discard(changes) }
                        RowIconButton(symbol: "plus", help: "Stage All") { git.stage(changes) }
                    }
                }
                Text("\(changes.count)")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .glassEffect(.clear, in: .capsule)
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
            if expanded {
                ForEach(changes) { c in ChangeRow(change: c) }
                if changes.isEmpty {
                    Text("No changes").font(.system(size: 12)).foregroundStyle(.tertiary).padding(.horizontal, 22).padding(.vertical, 2)
                }
            }
        }
    }
}

struct ChangeRow: View {
    let change: GitChange
    @EnvironmentObject var git: GitViewModel
    @EnvironmentObject var workspace: Workspace
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: FileIcons.symbol(for: URL(fileURLWithPath: change.path)))
                .font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Text(change.fileName)
                .font(.system(size: 12.5))
                .strikethrough(change.code == "D")
                .lineLimit(1)
            Text(change.directory)
                .font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
            Spacer(minLength: 2)
            if hover {
                RowIconButton(symbol: "doc.text", help: "Open File") {
                    if let root = workspace.rootURL { workspace.openFile(root.appendingPathComponent(change.path)) }
                }
                if change.staged {
                    RowIconButton(symbol: "minus", help: "Unstage") { git.unstage([change]) }
                } else {
                    RowIconButton(symbol: "arrow.uturn.backward", help: "Discard Changes") { git.discard([change]) }
                    RowIconButton(symbol: "plus", help: "Stage") { git.stage([change]) }
                }
            }
            Text(change.label)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .frame(width: 14)
        }
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .frame(height: 24)
        .background(hover ? Color.primary.opacity(0.06) : .clear, in: .rect(cornerRadius: 7))
        .contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture { git.openDiff(change) }
        .help("\(change.path) — \(change.description)")
        .contextMenu {
            Button("Open Changes") { git.openDiff(change) }
            Button("Open File") { if let root = workspace.rootURL { workspace.openFile(root.appendingPathComponent(change.path)) } }
            Divider()
            if change.staged { Button("Unstage") { git.unstage([change]) } } else {
                Button("Stage") { git.stage([change]) }
                Button("Discard Changes", role: .destructive) { git.discard([change]) }
            }
        }
    }

    private var color: Color {
        switch change.code {
        case "M": .orange
        case "A", "?": .green
        case "D": .red
        case "U": .pink
        default: .teal
        }
    }
}

struct CommitRow: View {
    let commit: GitCommit
    @EnvironmentObject var git: GitViewModel
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            Circle().strokeBorder(Color.accentColor, lineWidth: 2).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(commit.subject).font(.system(size: 12)).lineLimit(1)
                Text("\(commit.author) · \(commit.relativeDate) · \(commit.hash)").font(.system(size: 10.5)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(hover ? Color.primary.opacity(0.06) : .clear, in: .rect(cornerRadius: 7))
        .contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture { git.openCommit(commit) }
    }
}
