import SwiftUI
import MarkdownUI

struct ClaudePanel: View {
    @EnvironmentObject var chat: ClaudeChat
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var workspace: Workspace
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            header
            if showSettings || !chat.isReady {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !chat.isReady { ClaudeSetupCard() }
                        VStack(spacing: 0) { ClaudeSettingsRows() }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .glassEffect(.clear, in: .rect(cornerRadius: 16))
                        if chat.isReady {
                            Button("Done") { withAnimation(.smooth) { showSettings = false } }
                                .buttonStyle(.glassProminent)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .padding(14)
                }
            } else {
                transcript
                if let approval = chat.pendingApproval {
                    ApprovalCard(request: approval)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                ClaudeComposer()
            }
        }
        .glassPanel(cornerRadius: 22)
        .animation(.smooth, value: chat.pendingApproval?.id)
    }

    private var header: some View {
        HStack(spacing: 8) {
            ClaudeMark(size: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text("Claude").font(.system(size: 13.5, weight: .semibold))
                Text(headerSubtitle)
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            Spacer()
            RowIconButton(symbol: "plus.bubble", help: "New Conversation") { chat.newChat() }
            RowIconButton(symbol: "slider.horizontal.3", help: "Claude Settings") { withAnimation(.smooth) { showSettings.toggle() } }
            RowIconButton(symbol: "xmark", help: "Close") { withAnimation(.smooth) { workspace.showClaudePanel = false } }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var headerSubtitle: String {
        guard settings.claudeBackend == .claudeCode else { return "via Claude API · \(ClaudeModelOption.label(for: settings.claudeModel))" }
        if case .signedIn(let email, _) = chat.auth, let email { return "via Claude Code · \(email)" }
        return "via Claude Code"
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if chat.messages.isEmpty {
                        ClaudeEmptyState()
                    }
                    ForEach(chat.messages) { msg in
                        ChatMessageView(message: msg)
                            .id(msg.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.messages.count) { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
        }
    }
}

struct ClaudeMark: View {
    let size: CGFloat
    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size * 0.52, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [Color(red: 0.85, green: 0.47, blue: 0.34), Color(red: 0.93, green: 0.62, blue: 0.42)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .circle)
            .glassEffect(.clear, in: .circle)
    }
}

struct ClaudeEmptyState: View {
    @EnvironmentObject var chat: ClaudeChat
    @EnvironmentObject var workspace: Workspace

    private let suggestions = [
        ("doc.text.magnifyingglass", "Explain this project's structure"),
        ("ladybug", "Find bugs in the current file"),
        ("checklist", "Write tests for the current file"),
        ("text.badge.checkmark", "Write a commit message for my changes"),
    ]

    var body: some View {
        VStack(spacing: 16) {
            ClaudeMark(size: 54).padding(.top, 30)
            Text("What can I help you build?").font(.system(size: 17, weight: .semibold))
            Text(workspace.rootURL == nil ? "Open a folder so I can work with your files." : "I can read, search, and edit files in \(workspace.projectName).")
                .font(.system(size: 12.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(spacing: 6) {
                ForEach(suggestions, id: \.1) { symbol, text in
                    Button { chat.send(text) } label: {
                        Label(text, systemImage: symbol)
                            .font(.system(size: 12.5))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct ChatMessageView: View {
    @ObservedObject var message: ChatMessage

    var body: some View {
        if message.role == .user {
            VStack(alignment: .trailing, spacing: 4) {
                if let label = message.contextLabel {
                    Label(label, systemImage: "doc.text")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(message.plainText)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .padding(.horizontal, 13).padding(.vertical, 9)
                    .glassEffect(.regular.tint(.accentColor.opacity(0.35)), in: .rect(cornerRadius: 16))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 30)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(message.blocks) { block in
                    ChatBlockView(block: block, streaming: message.isStreaming)
                }
                if message.isStreaming {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Working…").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                }
                if !message.isStreaming && !message.plainText.isEmpty {
                    HStack {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(message.plainText, forType: .string)
                        } label: { Label("Copy", systemImage: "doc.on.doc").font(.system(size: 10.5)) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ChatBlockView: View {
    @ObservedObject var block: ChatBlock
    let streaming: Bool
    @State private var expanded = false

    var body: some View {
        switch block.kind {
        case .text:
            if !block.text.isEmpty {
                Markdown(block.text)
                    .markdownTheme(.liquidChat)
                    .textSelection(.enabled)
            }
        case .thinking:
            if !block.text.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Button { withAnimation(.smooth) { expanded.toggle() } } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "brain").font(.system(size: 11))
                            Text("Thinking").font(.system(size: 11.5, weight: .medium))
                            Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(expanded ? 90 : 0))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    if expanded {
                        Text(block.text).font(.system(size: 11.5)).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
        case .tool(let activity):
            ToolActivityView(activity: activity)
        case .error:
            Label {
                Text(block.text).font(.system(size: 12)).textSelection(.enabled)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .padding(10)
            .glassEffect(.regular.tint(.orange.opacity(0.18)), in: .rect(cornerRadius: 12))
        case .notice:
            Markdown(block.text)
                .markdownTheme(.liquidChat.text { FontSize(11.5); ForegroundColor(.secondary) })
        }
    }
}

struct ToolActivityView: View {
    @ObservedObject var activity: ToolActivity
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.smooth(duration: 0.2)) { expanded.toggle() } } label: {
                HStack(spacing: 7) {
                    Image(systemName: activity.symbol).font(.system(size: 11)).frame(width: 14)
                    Text(activity.summary)
                        .font(.system(size: 11.5, weight: .medium, design: activity.summary.contains("`") ? .monospaced : .default))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    statusIcon
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if expanded {
                if !activity.detail.isEmpty {
                    Text(activity.detail.prefix(4000))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if !activity.result.isEmpty {
                    Divider()
                    Text(activity.result.prefix(6000))
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .glassEffect(.clear.interactive(), in: .rect(cornerRadius: 11))
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch activity.status {
        case .running: ProgressView().controlSize(.mini)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 11))
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).font(.system(size: 11))
        case .awaitingApproval: Image(systemName: "hand.raised.fill").foregroundStyle(.orange).font(.system(size: 11))
        case .denied: Image(systemName: "nosign").foregroundStyle(.secondary).font(.system(size: 11))
        }
    }
}

struct ApprovalCard: View {
    let request: ApprovalRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: request.category == "command" ? "terminal" : "pencil.line").foregroundStyle(.orange)
                Text(request.category == "command" ? "Claude wants to run a command" : "Claude wants to edit a file")
                    .font(.system(size: 12, weight: .semibold))
            }
            Text(request.title).font(.system(size: 11.5, design: .monospaced)).lineLimit(2)
            ScrollView {
                Text(request.detail)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 140)
            HStack(spacing: 6) {
                Button("Deny") { request.respond(.deny) }.buttonStyle(.glass)
                Spacer()
                Button(request.category == "command" ? "Always Allow Commands" : "Always Allow Edits") { request.respond(.allowAlways) }
                    .buttonStyle(.glass)
                Button("Allow") { request.respond(.allow) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .controlSize(.small)
        }
        .padding(12)
        .glassEffect(.regular.tint(.orange.opacity(0.14)), in: .rect(cornerRadius: 16))
    }
}

struct ClaudeComposer: View {
    @EnvironmentObject var chat: ClaudeChat
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var settings: AppSettings
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if chat.draft.isEmpty {
                    Text("Ask Claude to explain, fix, or build…")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $chat.draft)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .focused($focused)
                    .frame(minHeight: 22, maxHeight: 160)
                    .fixedSize(horizontal: false, vertical: true)
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.shift) { return .ignored }
                        chat.send()
                        return .handled
                    }
            }
            HStack(spacing: 6) {
                if let doc = workspace.activeDocument {
                    Button { chat.includeEditorContext.toggle() } label: {
                        Label(doc.url.lastPathComponent, systemImage: chat.includeEditorContext ? "doc.text.fill" : "doc.text")
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .foregroundStyle(chat.includeEditorContext ? .primary : .tertiary)
                            .strikethrough(!chat.includeEditorContext)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.interactive(), in: .capsule)
                    .help(chat.includeEditorContext ? "Current file and selection are sent as context. Click to exclude." : "Click to include the current file as context")
                }
                Menu {
                    Picker("Model", selection: $settings.claudeModel) {
                        ForEach(ClaudeModelOption.all) { Text($0.label).tag($0.id) }
                    }
                    if settings.claudeBackend == .api {
                        Picker("Effort", selection: $settings.claudeEffort) {
                            ForEach(["low", "medium", "high", "xhigh", "max"], id: \.self) { Text($0.capitalized).tag($0) }
                        }
                    }
                } label: {
                    Text(ClaudeModelOption.label(for: settings.claudeModel))
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .glassEffect(.clear.interactive(), in: .capsule)
                Spacer()
                if chat.isRunning {
                    GlassIconButton(symbol: "stop.fill", help: "Stop", size: 30, prominent: true) { chat.stop() }
                } else {
                    GlassIconButton(symbol: "arrow.up", help: "Send (↩)", size: 30, prominent: !chat.draft.isEmpty) { chat.send() }
                        .disabled(chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(12)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
        .padding(10)
        .onAppear { focused = true }
    }
}

struct ClaudeSetupCard: View {
    @EnvironmentObject var chat: ClaudeChat
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect Claude").font(.system(size: 14, weight: .semibold))
            if settings.claudeBackend == .claudeCode && chat.cliPath != nil {
                Text("Claude Code is installed but not signed in. Sign in once in the terminal; LiquidCode picks it up automatically.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                HStack {
                    Button("Sign In…") { chat.signInWithClaudeCode() }.buttonStyle(.glassProminent)
                    Button("Check Again") { chat.detectCLI(announce: true) }.buttonStyle(.glass)
                    if chat.isDetecting { ProgressView().controlSize(.small) }
                }
            } else if settings.claudeBackend == .claudeCode {
                Text("The Claude Code CLI wasn't found. Install it (it runs in the terminal below), then sign in once. Or switch to the Claude API backend and use an API key.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                HStack {
                    Button("Install Claude Code") { chat.installClaudeCode() }.buttonStyle(.glassProminent)
                    Button("Check Again") { chat.detectCLI(announce: true) }.buttonStyle(.glass)
                    if chat.isDetecting { ProgressView().controlSize(.small) }
                }
            } else {
                Text("Paste an Anthropic API key below. It's stored in your macOS Keychain.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                Link("Get an API key", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                    .font(.system(size: 12))
            }
        }
        .padding(14)
        .glassEffect(.regular.tint(.orange.opacity(0.12)), in: .rect(cornerRadius: 16))
    }
}

/// Shows whether the Claude Code CLI is installed and signed in.
struct ClaudeCodeStatusRow: View {
    @EnvironmentObject var chat: ClaudeChat

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(color)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if chat.isDetecting {
                ProgressView().controlSize(.small)
            }
            if chat.cliPath != nil {
                if case .signedIn = chat.auth {
                    Button("Sign Out") { chat.signOutOfClaudeCode() }.buttonStyle(.glass)
                } else {
                    Button("Sign In…") { chat.signInWithClaudeCode() }.buttonStyle(.glassProminent)
                }
            }
            Button("Detect") { chat.detectCLI(announce: true) }
                .buttonStyle(.glass)
                .disabled(chat.isDetecting)
        }
        .padding(.vertical, 9)
        .onAppear { chat.detectCLI() }
    }

    private var title: String {
        guard chat.cliPath != nil else { return "Claude Code not found" }
        return chat.auth.summary
    }

    private var subtitle: String {
        guard let path = chat.cliPath else { return "Install it, or set the CLI path below." }
        let shortPath = (path as NSString).abbreviatingWithTildeInPath
        return "Claude Code \(chat.cliVersion ?? "") · \(shortPath)"
    }

    private var icon: String {
        guard chat.cliPath != nil else { return "xmark.circle.fill" }
        switch chat.auth {
        case .signedIn: return "checkmark.circle.fill"
        case .signedOut: return "person.crop.circle.badge.exclamationmark"
        case .unknown: return "questionmark.circle.fill"
        }
    }

    private var color: Color {
        guard chat.cliPath != nil else { return .red }
        switch chat.auth {
        case .signedIn: return .green
        case .signedOut: return .orange
        case .unknown: return .secondary
        }
    }
}

struct ClaudeSettingsRows: View {
    @EnvironmentObject var chat: ClaudeChat
    @EnvironmentObject var settings: AppSettings
    @State private var apiKey = ""

    var body: some View {
        SettingRow("Connection") {
            Picker("", selection: $settings.claudeBackend) { ForEach(ClaudeBackend.allCases) { Text($0.label).tag($0) } }
                .frame(width: 180)
        }
        SettingRow("Model") {
            Picker("", selection: $settings.claudeModel) { ForEach(ClaudeModelOption.all) { Text($0.label).tag($0.id) } }
                .frame(width: 140)
        }
        if settings.claudeBackend == .claudeCode {
            ClaudeCodeStatusRow()
            SettingRow("CLI Path", detail: "Optional override") {
                TextField("~/.local/bin/claude", text: $settings.claudeCLIPath)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .glassEffect(.clear.interactive(), in: .capsule)
                    .frame(width: 180)
                    .onSubmit { chat.detectCLI(announce: true) }
            }
            SettingRow("Permissions", detail: "What Claude Code may do without asking. Bash commands need Bypass.") {
                Picker("", selection: $settings.claudePermissionMode) {
                    Text("Ask (read-only)").tag("default")
                    Text("Accept Edits").tag("acceptEdits")
                    Text("Plan Only").tag("plan")
                    Text("Bypass All").tag("bypassPermissions")
                }
                .frame(width: 160)
            }
        } else {
            SettingRow("API Key", detail: chat.hasAPIKey ? "Saved in Keychain" : "Required") {
                HStack {
                    SecureField(chat.hasAPIKey ? "••••••••" : "sk-ant-…", text: $apiKey)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .glassEffect(.clear.interactive(), in: .capsule)
                        .frame(width: 160)
                    Button("Save") { chat.setAPIKey(apiKey); apiKey = "" }
                        .buttonStyle(.glass)
                        .disabled(apiKey.isEmpty)
                }
            }
            SettingRow("Effort", detail: "Higher effort thinks longer on hard problems.") {
                Picker("", selection: $settings.claudeEffort) {
                    ForEach(["low", "medium", "high", "xhigh", "max"], id: \.self) { Text($0.capitalized).tag($0) }
                }
                .frame(width: 120)
            }
            SettingToggle("Auto-approve file edits", detail: "Commands always ask unless you choose Always Allow.", isOn: $settings.claudeAutoApproveEdits)
        }
    }
}

extension MarkdownUI.Theme {
    @MainActor
    static let liquidChat = Theme()
        .text {
            FontSize(13)
        }
        .code {
            FontFamilyVariant(.monospaced)
            FontSize(.em(0.9))
            BackgroundColor(Color.primary.opacity(0.08))
        }
        .codeBlock { configuration in
            ScrollView(.horizontal) {
                configuration.label
                    .markdownTextStyle {
                        FontFamilyVariant(.monospaced)
                        FontSize(.em(0.88))
                    }
                    .padding(10)
            }
            .glassEffect(.clear, in: .rect(cornerRadius: 10))
            .markdownMargin(top: 4, bottom: 8)
        }
        .paragraph { configuration in
            configuration.label
                .lineSpacing(2.5)
                .markdownMargin(top: 0, bottom: 8)
        }
        .heading1 { c in c.label.markdownTextStyle { FontWeight(.bold); FontSize(.em(1.3)) }.markdownMargin(top: 8, bottom: 6) }
        .heading2 { c in c.label.markdownTextStyle { FontWeight(.bold); FontSize(.em(1.15)) }.markdownMargin(top: 8, bottom: 6) }
        .heading3 { c in c.label.markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.05)) }.markdownMargin(top: 6, bottom: 4) }
        .listItem { c in c.label.markdownMargin(top: .em(0.15)) }
        .link { ForegroundColor(.accentColor) }
}
