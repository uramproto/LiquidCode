import SwiftUI

struct ContentView: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var extensions: ExtensionManager

    @AppStorage("layout.sidebarWidth") private var sidebarWidth = 270.0
    @AppStorage("layout.panelHeight") private var panelHeight = 260.0
    @AppStorage("layout.claudeWidth") private var claudeWidth = 400.0

    private var claudeVisible: Bool {
        workspace.showClaudePanel && extensions.isInstalled(ExtensionManager.claudeID)
    }

    var body: some View {
        ZStack {
            BackdropView()

            VStack(spacing: 6) {
                TitleBar()
                HStack(spacing: 0) {
                    ActivityBar()
                        .padding(.trailing, 8)
                    if workspace.showSidebar {
                        SidebarView()
                            .frame(width: sidebarWidth)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                        ResizeHandle(axis: .horizontal, value: $sidebarWidth, range: 180...560)
                    }
                    VStack(spacing: 0) {
                        EditorArea()
                        if workspace.showPanel {
                            ResizeHandle(axis: .vertical, value: $panelHeight, range: 120...700)
                            BottomPanel()
                                .frame(height: panelHeight)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .frame(minWidth: 360)
                    if claudeVisible {
                        ResizeHandle(axis: .horizontal, value: $claudeWidth, range: 300...760, invert: true)
                        ClaudePanel()
                            .frame(width: claudeWidth)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                StatusBar()
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)

            if let mode = workspace.paletteMode {
                CommandPalette(mode: mode)
                    .transition(.asymmetric(insertion: .scale(scale: 0.96, anchor: .top).combined(with: .opacity), removal: .opacity))
                    .zIndex(10)
            }

            if let toast = workspace.toast {
                VStack {
                    Spacer()
                    ToastView(toast: toast)
                        .padding(.bottom, 44)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(11)
                .allowsHitTesting(true)
            }
        }
        .ignoresSafeArea()
        .background(WindowConfigurator(transparent: settings.backdrop.isTransparent))
        .containerBackground(settings.backdrop.isTransparent ? AnyShapeStyle(Color.clear) : AnyShapeStyle(.background), for: .window)
        .animation(.smooth(duration: 0.28), value: workspace.showSidebar)
        .animation(.smooth(duration: 0.28), value: workspace.showPanel)
        .animation(.smooth(duration: 0.28), value: claudeVisible)
        .sheet(isPresented: $workspace.showGitHubLogin) { GitHubLoginSheet() }
        .sheet(isPresented: $workspace.showCloneSheet) { CloneRepositorySheet() }
        .sheet(isPresented: $workspace.showPublishSheet) { PublishRepositorySheet() }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async {
                        var dir: ObjCBool = false
                        if FileManager.default.fileExists(atPath: url.path, isDirectory: &dir), dir.boolValue {
                            workspace.openFolder(url)
                        } else {
                            workspace.openFile(url)
                        }
                    }
                }
            }
            return true
        }
    }
}

// MARK: - Title bar

struct TitleBar: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var extensions: ExtensionManager

    var body: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 70, height: 1) // traffic lights

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    GlassIconButton(symbol: "sidebar.left", help: "Toggle Sidebar (⌘B)", size: 26) {
                        withAnimation(.smooth) { workspace.showSidebar.toggle() }
                    }
                    GlassIconButton(symbol: "chevron.left", help: "Previous Tab", size: 26) { workspace.selectNextTab(-1) }
                    GlassIconButton(symbol: "chevron.right", help: "Next Tab", size: 26) { workspace.selectNextTab(1) }
                }
            }

            Spacer(minLength: 20)

            Button {
                workspace.showPalette(.files)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold))
                    Text(workspace.rootURL == nil ? "LiquidCode" : workspace.projectName)
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                    Text("⌘P").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.tertiary)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .frame(width: 380, height: 26)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .help("Search files, run commands (⌘P / ⇧⌘P)")

            Spacer(minLength: 20)

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    GlassIconButton(symbol: "rectangle.bottomthird.inset.filled", help: "Toggle Panel (⌘J)", size: 26) { workspace.togglePanel() }
                    if extensions.isInstalled(ExtensionManager.claudeID) {
                        GlassIconButton(symbol: "sparkle", help: "Toggle Claude (⇧⌘L)", size: 26, prominent: workspace.showClaudePanel) {
                            workspace.toggleSidebar(.claude)
                        }
                    }
                    GlassIconButton(symbol: "gearshape", help: "Settings (⌘,)", size: 26) { workspace.openSpecial(.settings) }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 38)
        .padding(.top, 2)
        .contentShape(.rect)
        .gesture(WindowDragGesture())
        .onTapGesture(count: 2) { NSApp.keyWindow?.zoom(nil) }
    }
}

// MARK: - Activity bar

struct ActivityBar: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var git: GitViewModel
    @EnvironmentObject var extensions: ExtensionManager
    @EnvironmentObject var github: GitHubAuth
    @EnvironmentObject var settings: AppSettings
    @Namespace private var ns

    private var sections: [SidebarSection] {
        var s: [SidebarSection] = [.explorer, .search, .sourceControl, .extensions]
        if extensions.isInstalled(ExtensionManager.claudeID) { s.append(.claude) }
        return s
    }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 8) {
                ForEach(sections) { section in
                    let selected = section == .claude ? workspace.showClaudePanel : (workspace.showSidebar && workspace.sidebarSection == section)
                    Button {
                        workspace.toggleSidebar(section)
                    } label: {
                        Image(systemName: section.symbol)
                            .font(.system(size: 16, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.primary : Color.secondary)
                            .frame(width: 40, height: 40)
                            .overlay(alignment: .topTrailing) {
                                if section == .sourceControl && git.changeCount > 0 {
                                    Text("\(min(git.changeCount, 99))")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 4)
                                        .frame(minWidth: 16, minHeight: 16)
                                        .background(Color.accentColor, in: .capsule)
                                        .offset(x: 2, y: -1)
                                }
                            }
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(selected ? .regular.tint(settings.glassTint.color.opacity(0.45)).interactive() : .regular.interactive(), in: .circle)
                    .glassEffectID(section.id, in: ns)
                    .help(section.title)
                }

                Spacer(minLength: 0)

                Menu {
                    if let user = github.user, github.isSignedIn {
                        Text("Signed in as \(user.login)")
                        Button("Clone Repository…") { workspace.showCloneSheet = true }
                        Divider()
                        Button("Sign Out of GitHub", role: .destructive) { github.signOut() }
                    } else {
                        Button("Sign in to GitHub…") { workspace.showGitHubLogin = true }
                    }
                } label: {
                    AccountAvatar(size: 40)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: .circle)
                .help(github.user.map { "GitHub: \($0.login)" } ?? "Accounts")

                Button { workspace.openSpecial(.settings) } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .help("Settings")
            }
            .padding(.vertical, 4)
        }
        .frame(width: 48)
    }
}

struct AccountAvatar: View {
    @EnvironmentObject var github: GitHubAuth
    let size: CGFloat

    var body: some View {
        Group {
            if let s = github.user?.avatar_url, let url = URL(string: s), github.isSignedIn {
                AsyncImage(url: url) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "person.crop.circle").font(.system(size: size * 0.45))
                }
                .frame(width: size * 0.62, height: size * 0.62)
                .clipShape(.circle)
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .contentShape(.circle)
    }
}

// MARK: - Toast

struct ToastView: View {
    let toast: Toast
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.isError ? .orange : .green)
            Text(toast.message)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(3)
            Button { withAnimation { workspace.toast = nil } } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(maxWidth: 560)
        .glassEffect(.regular.interactive(), in: .capsule)
        .shadow(color: .black.opacity(0.15), radius: 16, y: 6)
    }
}
