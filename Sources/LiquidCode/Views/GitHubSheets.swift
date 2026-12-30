import SwiftUI

struct SheetChrome<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .glassEffect(.regular.tint(.accentColor.opacity(0.4)), in: .circle)
                Text(title).font(.system(size: 20, weight: .bold))
                Spacer()
                GlassIconButton(symbol: "xmark", help: "Close", size: 28) { dismiss() }
            }
            content
        }
        .padding(26)
        .frame(width: 520)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .presentationBackground(.clear)
    }
}

struct GitHubLoginSheet: View {
    @EnvironmentObject var github: GitHubAuth
    @EnvironmentObject var settings: AppSettings
    @State private var useToken = false
    @State private var token = ""
    @State private var clientID = ""

    var body: some View {
        SheetChrome(title: "Sign in to GitHub", symbol: "person.badge.key") {
            Picker("", selection: $useToken) {
                Text("Browser (Device Code)").tag(false)
                Text("Personal Access Token").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if useToken {
                Text("Create a token with **repo**, **read:user**, **user:email** and **workflow** scopes, then paste it below.")
                    .font(.system(size: 12.5)).foregroundStyle(.secondary)
                Link(destination: URL(string: "https://github.com/settings/tokens/new?scopes=repo,read:user,user:email,workflow&description=LiquidCode")!) {
                    Label("Create a token on GitHub", systemImage: "arrow.up.right.square")
                }
                .font(.system(size: 12.5))
                SecureField("ghp_… or github_pat_…", text: $token)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .glassEffect(.clear.interactive(), in: .capsule)
                    .onSubmit { github.signIn(personalAccessToken: token) }
                Button {
                    github.signIn(personalAccessToken: token)
                } label: {
                    Text(github.isWorking ? "Checking…" : "Sign In").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .disabled(token.isEmpty || github.isWorking)
            } else if let session = github.deviceSession {
                VStack(spacing: 14) {
                    Text("Enter this code on GitHub. It's already on your clipboard.")
                        .font(.system(size: 12.5)).foregroundStyle(.secondary)
                    Text(session.userCode)
                        .font(.system(size: 36, weight: .bold, design: .monospaced))
                        .tracking(4)
                        .textSelection(.enabled)
                        .padding(.horizontal, 28).padding(.vertical, 14)
                        .glassEffect(.regular.tint(.accentColor.opacity(0.2)), in: .rect(cornerRadius: 18))
                    HStack {
                        Button("Open GitHub") { NSWorkspace.shared.open(session.verificationURL) }
                            .buttonStyle(.glassProminent)
                        Button("Copy Code") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(session.userCode, forType: .string)
                        }
                        .buttonStyle(.glass)
                        Button("Cancel") { github.cancelDeviceFlow() }.buttonStyle(.glass)
                    }
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for you to authorize LiquidCode…").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                if settings.githubClientID.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("One-time setup: browser sign-in needs a GitHub OAuth App client ID.")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("Create an OAuth App (any homepage/callback URL works), tick **Enable Device Flow**, and paste its Client ID here. Or use a Personal Access Token instead.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        Link(destination: URL(string: "https://github.com/settings/applications/new")!) {
                            Label("Register a new OAuth App", systemImage: "arrow.up.right.square")
                        }
                        .font(.system(size: 12.5))
                        HStack {
                            TextField("Client ID", text: $clientID)
                                .textFieldStyle(.plain)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .glassEffect(.clear.interactive(), in: .capsule)
                            Button("Save") { settings.githubClientID = clientID.trimmingCharacters(in: .whitespaces) }
                                .buttonStyle(.glass)
                                .disabled(clientID.isEmpty)
                        }
                    }
                } else {
                    Text("LiquidCode will open github.com in your browser. Approve access and you're done.")
                        .font(.system(size: 12.5)).foregroundStyle(.secondary)
                    Button {
                        github.startDeviceFlow()
                    } label: {
                        Label(github.isWorking ? "Contacting GitHub…" : "Continue with GitHub", systemImage: "arrow.up.forward.app")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .disabled(github.isWorking)
                }
            }

            if let error = github.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
        }
        .onAppear { clientID = settings.githubClientID; github.errorMessage = nil }
    }
}

struct CloneRepositorySheet: View {
    @EnvironmentObject var github: GitHubAuth
    @EnvironmentObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var repos: [GitHubRepo] = []
    @State private var filter = ""
    @State private var loading = false
    @State private var cloning = false

    var body: some View {
        SheetChrome(title: "Clone Repository", symbol: "arrow.down.circle") {
            GlassTextField(placeholder: "https://github.com/owner/repo.git", text: $url, symbol: "link") { clone(url) }

            if github.isSignedIn {
                GlassTextField(placeholder: "Filter your repositories", text: $filter, symbol: "magnifyingglass")
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if loading { ProgressView().padding() }
                        ForEach(repos.filter { filter.isEmpty || $0.full_name.localizedCaseInsensitiveContains(filter) }) { repo in
                            Button { clone(repo.clone_url, name: repo.name) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: repo.private ? "lock" : "book.closed")
                                        .foregroundStyle(.secondary).frame(width: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(repo.full_name).font(.system(size: 13, weight: .medium))
                                        if let d = repo.description, !d.isEmpty {
                                            Text(d).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if let lang = repo.language {
                                        Text(lang).font(.system(size: 10.5)).foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 280)
                .glassEffect(.clear, in: .rect(cornerRadius: 16))
            } else {
                Button("Sign in to GitHub to browse your repositories") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { workspace.showGitHubLogin = true }
                }
                .buttonStyle(.glass)
            }

            HStack {
                if cloning {
                    ProgressView().controlSize(.small)
                    Text("Cloning…").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Clone…") { clone(url) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(url.isEmpty || cloning)
            }
        }
        .task {
            guard github.isSignedIn else { return }
            loading = true
            repos = (try? await github.repositories()) ?? []
            loading = false
        }
    }

    private func clone(_ remote: String, name: String? = nil) {
        let remote = remote.trimmingCharacters(in: .whitespaces)
        guard !remote.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Clone Here"
        panel.message = "Choose where to put the repository"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let folder = name ?? (remote.split(separator: "/").last.map { String($0).replacingOccurrences(of: ".git", with: "") } ?? "repo")
        cloning = true
        Task {
            let dest = await GitViewModel.clone(remote, into: parent, name: folder)
            cloning = false
            if let dest {
                dismiss()
                workspace.openFolder(dest)
                workspace.toastMessage("Cloned \(folder)")
            }
        }
    }
}

struct PublishRepositorySheet: View {
    @EnvironmentObject var git: GitViewModel
    @EnvironmentObject var github: GitHubAuth
    @EnvironmentObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var isPrivate = true
    @State private var working = false

    var body: some View {
        SheetChrome(title: "Publish to GitHub", symbol: "icloud.and.arrow.up") {
            if !github.isSignedIn {
                Text("Sign in to GitHub first.").foregroundStyle(.secondary)
                Button("Sign In…") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { workspace.showGitHubLogin = true }
                }
                .buttonStyle(.glassProminent)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Repository name").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    GlassTextField(placeholder: "my-project", text: $name)
                    Text("Description (optional)").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).padding(.top, 6)
                    GlassTextField(placeholder: "What is this project?", text: $description)
                }
                Picker("", selection: $isPrivate) {
                    Label("Private", systemImage: "lock").tag(true)
                    Label("Public", systemImage: "globe").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("Creates github.com/\(github.user?.login ?? "you")/\(name.isEmpty ? "…" : name), commits your files if needed, and pushes.")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                HStack {
                    if working { ProgressView().controlSize(.small); Text(git.busyLabel ?? "Publishing…").font(.system(size: 12)).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Publish") {
                        working = true
                        Task {
                            let ok = await git.publish(name: name, isPrivate: isPrivate, description: description)
                            working = false
                            if ok { dismiss() }
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(name.isEmpty || working)
                }
            }
        }
        .onAppear {
            name = (workspace.rootURL?.lastPathComponent ?? "").replacingOccurrences(of: " ", with: "-")
        }
    }
}
