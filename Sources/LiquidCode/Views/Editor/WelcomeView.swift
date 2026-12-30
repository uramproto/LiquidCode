import SwiftUI
import MarkdownUI

struct WelcomeView: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var github: GitHubAuth
    @EnvironmentObject var extensions: ExtensionManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                HStack(spacing: 18) {
                    AppIconView()
                        .frame(width: 1024, height: 1024)
                        .scaleEffect(84 / 1024)
                        .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("LiquidCode").font(.system(size: 38, weight: .bold, design: .rounded))
                        Text("Code, beautifully.").font(.system(size: 16)).foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .top, spacing: 40) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Start").font(.system(size: 15, weight: .semibold))
                        WelcomeAction(symbol: "doc.badge.plus", title: "New File…") { workspace.newUntitledFile() }
                        WelcomeAction(symbol: "doc", title: "Open File…") { workspace.promptOpenFile() }
                        WelcomeAction(symbol: "folder", title: "Open Folder…") { workspace.promptOpenFolder() }
                        WelcomeAction(symbol: "arrow.down.circle", title: "Clone Git Repository…") { workspace.showCloneSheet = true }
                        if !github.isSignedIn {
                            WelcomeAction(symbol: "person.badge.key", title: "Sign in to GitHub…") { workspace.showGitHubLogin = true }
                        }

                        if !workspace.recentFolders.isEmpty {
                            Text("Recent").font(.system(size: 15, weight: .semibold)).padding(.top, 18)
                            ForEach(workspace.recentFolders.prefix(8), id: \.self) { url in
                                Button { workspace.openFolder(url) } label: {
                                    HStack(spacing: 8) {
                                        Text(url.lastPathComponent).foregroundStyle(Color.accentColor)
                                        Text((url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                                            .foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                                    }
                                    .font(.system(size: 13))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(minWidth: 260, alignment: .leading)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Walkthroughs").font(.system(size: 15, weight: .semibold))
                        if !extensions.isInstalled(ExtensionManager.claudeID) {
                            WelcomeCard(symbol: "sparkle", color: .orange, title: "Install Claude",
                                        detail: "Chat with Claude and let it edit your project, right in the editor.") {
                                workspace.openSpecial(.extensionDetail(ExtensionManager.claudeID))
                            }
                        } else {
                            WelcomeCard(symbol: "sparkle", color: .orange, title: "Ask Claude",
                                        detail: "Open the Claude panel with ⇧⌘L and describe what you want to build.") {
                                withAnimation(.smooth) { workspace.showClaudePanel = true }
                            }
                        }
                        WelcomeCard(symbol: "arrow.triangle.branch", color: .blue, title: "Commit to GitHub",
                                    detail: "Sign in once, then stage, commit, and push from Source Control.") {
                            if github.isSignedIn { workspace.toggleSidebar(.sourceControl) } else { workspace.showGitHubLogin = true }
                        }
                        WelcomeCard(symbol: "command", color: .purple, title: "Command Palette",
                                    detail: "Everything is a keystroke away with ⇧⌘P.") { workspace.showPalette(.commands) }
                        WelcomeCard(symbol: "paintpalette", color: .pink, title: "Make it yours",
                                    detail: "Tune the window glass, tint, and syntax theme in Settings.") { workspace.openSpecial(.settings) }
                    }
                    .frame(maxWidth: 420)
                }
            }
            .padding(48)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct WelcomeAction: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 13.5))
                .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
    }
}

struct WelcomeCard: View {
    let symbol: String
    let color: Color
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(color.gradient, in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13.5, weight: .semibold))
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
    }
}

// MARK: - Extension detail

struct ExtensionDetailView: View {
    let id: String
    @EnvironmentObject var extensions: ExtensionManager

    var body: some View {
        if let info = extensions.info(for: id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 20) {
                        ExtensionIcon(info: info, size: 96)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(info.name).font(.system(size: 28, weight: .bold))
                            HStack(spacing: 8) {
                                Text(info.publisher).foregroundStyle(Color.accentColor)
                                Text("v\(info.version)").foregroundStyle(.secondary)
                                ForEach(info.categories, id: \.self) { c in
                                    Text(c).font(.system(size: 10.5, weight: .medium))
                                        .padding(.horizontal, 8).padding(.vertical, 2)
                                        .glassEffect(.clear, in: .capsule)
                                }
                            }
                            .font(.system(size: 13))
                            Text(info.summary).font(.system(size: 14)).foregroundStyle(.secondary)
                            InstallButton(id: info.id).padding(.top, 6)
                        }
                    }
                    Divider()
                    Markdown(info.readme)
                        .markdownTheme(.gitHub.text { BackgroundColor(nil); FontSize(14) })
                        .textSelection(.enabled)
                }
                .padding(40)
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var github: GitHubAuth
    @EnvironmentObject var extensions: ExtensionManager
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var claude: ClaudeChat
    @State private var query = ""
    @State private var apiKey = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Settings").font(.system(size: 26, weight: .bold))

                SettingsGroup(title: "Appearance", symbol: "paintbrush") {
                    SettingRow("Appearance") {
                        Picker("", selection: $settings.appearance) { ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) } }
                            .pickerStyle(.segmented).frame(width: 240)
                    }
                    SettingRow("Window Background", detail: "Liquid Glass and Clear Glass are transparent and show what's behind the window. The others are animated gradients.") {
                        Picker("", selection: $settings.backdrop) { ForEach(BackdropStyle.allCases) { Text($0.label).tag($0) } }
                            .frame(width: 180)
                    }
                    if settings.backdrop.isTransparent {
                        SettingRow("Glass Tint Strength", detail: "Lower is more see-through; higher is easier to read.") {
                            HStack {
                                Slider(value: $settings.backdropTintStrength, in: 0...0.9)
                                    .frame(width: 180)
                                Text("\(Int(settings.backdropTintStrength * 100))%")
                                    .monospacedDigit()
                                    .frame(width: 40, alignment: .trailing)
                            }
                        }
                    }
                    SettingRow("Glass Tint") {
                        HStack(spacing: 8) {
                            ForEach(GlassTint.allCases) { tint in
                                Button { settings.glassTint = tint } label: {
                                    Circle()
                                        .fill(tint == .none ? AnyShapeStyle(.white.opacity(0.4)) : AnyShapeStyle(tint.color.gradient))
                                        .frame(width: 20, height: 20)
                                        .overlay(Circle().strokeBorder(.primary.opacity(settings.glassTint == tint ? 0.8 : 0), lineWidth: 2).padding(-3))
                                }
                                .buttonStyle(.plain)
                                .help(tint.label)
                            }
                        }
                    }
                }

                SettingsGroup(title: "Editor", symbol: "text.cursor") {
                    SettingRow("Font Size") {
                        HStack(spacing: 8) {
                            Text("\(Int(settings.fontSize)) pt").monospacedDigit()
                            Stepper("Font Size", value: $settings.fontSize, in: 8...32, step: 1)
                        }
                    }
                    SettingRow("Syntax Theme", detail: extensions.isInstalled(ExtensionManager.themesID) ? nil : "Install Glass Themes for more themes.") {
                        Picker("", selection: $settings.syntaxTheme) {
                            ForEach(SyntaxTheme.all.filter { !$0.requiresExtension || extensions.isInstalled(ExtensionManager.themesID) }) { Text($0.id).tag($0.id) }
                        }
                        .frame(width: 200)
                        .onChange(of: settings.syntaxTheme) { EditorHostCache.rehighlightAll() }
                    }
                    SettingRow("Tab Size") {
                        Picker("", selection: $settings.tabSize) { ForEach([2, 4, 8], id: \.self) { Text("\($0)").tag($0) } }
                            .pickerStyle(.segmented).frame(width: 140)
                    }
                    SettingToggle("Insert Spaces", isOn: $settings.insertSpaces)
                    SettingToggle("Word Wrap", isOn: $settings.wordWrap)
                    SettingToggle("Line Numbers", isOn: $settings.showLineNumbers)
                    SettingToggle("Highlight Current Line", isOn: $settings.highlightCurrentLine)
                    SettingToggle("Auto-Close Brackets and Quotes", isOn: $settings.autoClosePairs)
                }

                SettingsGroup(title: "Languages", symbol: "chevron.left.forwardslash.chevron.right") {
                    LanguagesSettingsRows()
                }

                SettingsGroup(title: "Files", symbol: "doc") {
                    SettingToggle("Auto Save", detail: "Save files a second after you stop typing.", isOn: $settings.autoSave)
                    SettingToggle("Show Hidden Files", isOn: $settings.showHiddenFiles)
                        .onChange(of: settings.showHiddenFiles) { workspace.refreshTree() }
                }

                SettingsGroup(title: "GitHub", symbol: "arrow.triangle.branch") {
                    SettingRow("Account") {
                        if let user = github.user, github.isSignedIn {
                            HStack {
                                AccountAvatar(size: 28)
                                Text(user.login)
                                Button("Sign Out") { github.signOut() }.buttonStyle(.glass)
                            }
                        } else {
                            Button("Sign In…") { workspace.showGitHubLogin = true }.buttonStyle(.glassProminent)
                        }
                    }
                    SettingRow("OAuth App Client ID", detail: "From a GitHub OAuth App with Device Flow enabled. Used for one-click sign-in.") {
                        TextField("Iv1.…", text: $settings.githubClientID)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .glassEffect(.clear.interactive(), in: .capsule)
                            .frame(width: 260)
                    }
                }

                if extensions.isInstalled(ExtensionManager.claudeID) {
                    SettingsGroup(title: "Claude", symbol: "sparkle") {
                        ClaudeSettingsRows()
                    }
                }

                if extensions.isInstalled(ExtensionManager.discordID) {
                    SettingsGroup(title: "Discord Rich Presence", symbol: "person.2.wave.2") {
                        DiscordSettingsRows()
                    }
                }
            }
            .padding(36)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(title, systemImage: symbol)
                .font(.system(size: 14, weight: .semibold))
                .padding(.bottom, 10)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
        }
    }
}

struct SettingRow<Control: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder var control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            Spacer()
            control.labelsHidden()
        }
        .padding(.vertical, 9)
    }
}

struct SettingToggle: View {
    let title: String
    var detail: String? = nil
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self._isOn = isOn
    }

    var body: some View {
        SettingRow(title, detail: detail) { Toggle("", isOn: $isOn).toggleStyle(.switch) }
    }
}
