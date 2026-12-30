import SwiftUI
import AppKit

@MainActor
final class GitViewModel: ObservableObject {
    @Published private(set) var root: URL?
    @Published private(set) var isRepo = false
    @Published private(set) var status = GitStatus()
    @Published private(set) var branches: [String] = []
    @Published private(set) var remoteBranches: [String] = []
    @Published private(set) var commits: [GitCommit] = []
    @Published private(set) var remotes: [String: String] = [:]
    @Published var commitMessage = ""
    @Published private(set) var busyLabel: String?
    @Published private(set) var decorations: [String: Character] = [:]

    private var refreshWork: DispatchWorkItem?
    private var service: GitService? { root.map(GitService.init) }

    var changeCount: Int { status.staged.count + status.unstaged.count }
    var hasRemote: Bool { !remotes.isEmpty }
    var isBusy: Bool { busyLabel != nil }

    func setRoot(_ url: URL?) {
        root = url
        status = GitStatus()
        isRepo = false
        commits = []
        branches = []
        decorations = [:]
        refresh()
    }

    func scheduleRefresh() {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func refresh() {
        guard let service else { return }
        Task {
            let repo = await service.isRepository()
            guard repo else {
                self.isRepo = false
                self.status = GitStatus()
                self.decorations = [:]
                return
            }
            async let s = service.status()
            async let b = service.branches()
            async let rb = service.remoteBranches()
            async let l = service.log()
            async let r = service.remotes()
            let (status, branches, remoteBranches, log, remotes) = await (s, b, rb, l, r)
            self.isRepo = true
            self.status = status
            self.branches = branches
            self.remoteBranches = remoteBranches
            self.commits = log
            self.remotes = remotes
            var deco: [String: Character] = [:]
            for c in status.staged { deco[c.path] = c.code }
            for c in status.unstaged { deco[c.path] = c.code == "?" ? "U" : c.code }
            self.decorations = deco
        }
    }

    /// Git status letter for a file (or "•" for folders containing changes).
    func decoration(for url: URL) -> Character? {
        guard let root else { return nil }
        let rel = url.path.hasPrefix(root.path + "/") ? String(url.path.dropFirst(root.path.count + 1)) : url.path
        if let d = decorations[rel] { return d }
        let prefix = rel + "/"
        return decorations.keys.contains { $0.hasPrefix(prefix) } ? "•" : nil
    }

    // MARK: - Operations

    @discardableResult
    private func perform(_ label: String, _ args: [String], auth: Bool = false, quiet: Bool = false) async -> ProcessResult? {
        guard let service else { return nil }
        busyLabel = label
        defer { busyLabel = nil }
        let env = auth ? GitService.authEnvironment() : [:]
        Workspace.shared.log("> git \(args.joined(separator: " "))")
        let r = await service.run(args, env: env)
        if !r.combined.isEmpty { Workspace.shared.log(r.combined.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if !r.ok && !quiet {
            let msg = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            Workspace.shared.toastMessage("Git: " + (msg.split(separator: "\n").last.map(String.init) ?? "\(label) failed"), isError: true)
        }
        refresh()
        return r
    }

    func stage(_ changes: [GitChange]) {
        guard !changes.isEmpty else { return }
        Task { await perform("Staging", ["add", "-A", "--"] + changes.map(\.path)) }
    }

    func stageAll() {
        Task { await perform("Staging", ["add", "-A"]) }
    }

    func unstage(_ changes: [GitChange]) {
        guard !changes.isEmpty else { return }
        let args = status.noCommits ? ["rm", "--cached", "-r", "-q", "--"] : ["restore", "--staged", "--"]
        Task { await perform("Unstaging", args + changes.map(\.path)) }
    }

    func unstageAll() { unstage(status.staged) }

    func discard(_ changes: [GitChange]) {
        guard let root, !changes.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = changes.count == 1 ? "Discard changes in \(changes[0].fileName)?" : "Discard changes in \(changes.count) files?"
        alert.informativeText = "This can't be undone. Untracked files will be moved to the Trash."
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let untracked = changes.filter { $0.code == "?" }
        let tracked = changes.filter { $0.code != "?" }
        for c in untracked {
            try? FileManager.default.trashItem(at: root.appendingPathComponent(c.path), resultingItemURL: nil)
        }
        Task {
            if !tracked.isEmpty { await perform("Discarding", ["restore", "--"] + tracked.map(\.path)) }
            refresh()
            for tab in Workspace.shared.tabs { tab.document?.reloadIfChangedOnDisk(force: true) }
        }
    }

    func commit(andPush: Bool = false) {
        let message = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else {
            Workspace.shared.toastMessage("Enter a commit message first", isError: true)
            return
        }
        Workspace.shared.saveAll()
        Task {
            guard let service else { return }
            // Smart commit: nothing staged means commit everything.
            if status.staged.isEmpty {
                guard changeCount > 0 else {
                    Workspace.shared.toastMessage("There are no changes to commit", isError: true)
                    return
                }
                await perform("Staging", ["add", "-A"])
            }
            var args: [String] = []
            if await service.configValue("user.email") == nil, let identity = await GitHubAuth.shared.commitIdentity() {
                args += ["-c", "user.name=\(identity.name)", "-c", "user.email=\(identity.email)"]
            }
            args += ["commit", "-m", message]
            if let r = await perform("Committing", args), r.ok {
                commitMessage = ""
                Workspace.shared.toastMessage("Committed: \(message.split(separator: "\n").first ?? "")")
                if andPush { await pushNow() }
            }
        }
    }

    func push() { Task { await pushNow() } }

    private func pushNow() async {
        guard ensureSignedIn() else { return }
        guard hasRemote else {
            Workspace.shared.showPublishSheet = true
            return
        }
        let args = status.upstream == nil ? ["push", "-u", "origin", "HEAD"] : ["push"]
        if let r = await perform("Pushing", args, auth: true), r.ok {
            Workspace.shared.toastMessage("Pushed to \(status.upstream ?? "origin/\(status.branch)")")
        }
    }

    func pull() {
        Task {
            if let r = await perform("Pulling", ["pull", "--no-rebase"], auth: true), r.ok {
                Workspace.shared.toastMessage("Pulled latest changes")
                for tab in Workspace.shared.tabs { tab.document?.reloadIfChangedOnDisk(force: true) }
            }
        }
    }

    func fetch() {
        Task { await perform("Fetching", ["fetch", "--all", "--prune"], auth: true) }
    }

    func sync() {
        Task {
            guard let r = await perform("Pulling", ["pull", "--no-rebase"], auth: true), r.ok else { return }
            await pushNow()
        }
    }

    func checkout(_ branch: String) {
        Task {
            var name = branch
            var args = ["checkout", name]
            if let slash = branch.firstIndex(of: "/"), remoteBranches.contains(branch) {
                name = String(branch[branch.index(after: slash)...])
                args = branches.contains(name) ? ["checkout", name] : ["checkout", "-b", name, "--track", branch]
            }
            if let r = await perform("Switching", args), r.ok {
                Workspace.shared.toastMessage("Switched to \(name)")
                for tab in Workspace.shared.tabs { tab.document?.reloadIfChangedOnDisk(force: true) }
            }
        }
    }

    func createBranch() {
        let alert = NSAlert()
        alert.messageText = "Create Branch"
        alert.informativeText = "Branch name"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-")
        guard !name.isEmpty else { return }
        Task { await perform("Creating branch", ["checkout", "-b", name]) }
    }

    func initRepository() {
        Task {
            if let r = await perform("Initializing", ["init", "-b", "main"]), r.ok {
                Workspace.shared.toastMessage("Initialized a Git repository")
            }
        }
    }

    func openDiff(_ change: GitChange) {
        guard let service, let root else { return }
        if change.code == "D" && !change.staged {
            Task {
                let d = await service.diff(path: change.path, staged: false, untracked: false)
                Workspace.shared.openSpecial(.diff(title: "\(change.fileName) (Deleted)", path: change.path, diff: d))
            }
            return
        }
        Task {
            let d = await service.diff(path: change.path, staged: change.staged, untracked: change.code == "?")
            if d.isEmpty {
                Workspace.shared.openFile(root.appendingPathComponent(change.path))
            } else {
                Workspace.shared.openSpecial(.diff(title: "\(change.fileName) \(change.staged ? "(Staged)" : "(Working Tree)")", path: change.path, diff: d))
            }
        }
    }

    func openCommit(_ commit: GitCommit) {
        guard let service else { return }
        Task {
            let d = await service.showCommit(commit.hash)
            Workspace.shared.openSpecial(.diff(title: "\(commit.hash) \(commit.subject)", path: "commit:" + commit.hash, diff: d))
        }
    }

    func ensureSignedIn() -> Bool {
        if GitHubAuth.shared.isSignedIn { return true }
        // Non-GitHub remotes may still work through the user's own credential helper.
        if let origin = remotes["origin"], !origin.contains("github.com") { return true }
        Workspace.shared.showGitHubLogin = true
        return false
    }

    /// Creates a GitHub repository for this folder and pushes the current branch.
    func publish(name: String, isPrivate: Bool, description: String) async -> Bool {
        guard ensureSignedIn() else { return false }
        do {
            if !isRepo {
                await perform("Initializing", ["init", "-b", "main"])
            }
            if status.noCommits || commits.isEmpty {
                await perform("Staging", ["add", "-A"])
                var args: [String] = []
                if let identity = await GitHubAuth.shared.commitIdentity(), await service?.configValue("user.email") == nil {
                    args += ["-c", "user.name=\(identity.name)", "-c", "user.email=\(identity.email)"]
                }
                await perform("Committing", args + ["commit", "-m", "Initial commit"], quiet: true)
            }
            let repo = try await GitHubAuth.shared.createRepository(name: name, isPrivate: isPrivate, description: description)
            if remotes["origin"] != nil {
                await perform("Configuring remote", ["remote", "set-url", "origin", repo.cloneURL])
            } else {
                await perform("Configuring remote", ["remote", "add", "origin", repo.cloneURL])
            }
            guard let r = await perform("Pushing", ["push", "-u", "origin", "HEAD"], auth: true), r.ok else { return false }
            Workspace.shared.toastMessage("Published to github.com/\(repo.fullName)")
            return true
        } catch {
            Workspace.shared.showError("Publish failed", error)
            return false
        }
    }

    /// Clones a repository into `parent` and opens it.
    static func clone(_ url: String, into parent: URL, name: String) async -> URL? {
        let dest = parent.appendingPathComponent(name)
        Workspace.shared.log("> git clone \(url) \(dest.path)")
        let r = await ProcessRunner.run(GitService.gitPath, ["clone", "--progress", url, dest.path], cwd: parent, env: GitService.authEnvironment())
        Workspace.shared.log(r.combined)
        guard r.ok else {
            Workspace.shared.toastMessage("Clone failed: \(r.stderr.split(separator: "\n").last ?? "")", isError: true)
            return nil
        }
        return dest
    }
}
