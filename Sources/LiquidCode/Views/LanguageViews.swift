import SwiftUI

/// "⊗ 2  ⚠ 5" in the status bar; opens the Problems panel.
struct ProblemsStatusItem: View {
    @ObservedObject var services = LanguageServices.shared
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        Button { workspace.togglePanel(.problems) } label: {
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    Image(systemName: "xmark.circle").font(.system(size: 10.5, weight: .semibold))
                    Text("\(services.errorCount)")
                }
                .foregroundStyle(services.errorCount > 0 ? Color.red : .secondary)
                HStack(spacing: 3) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 10.5, weight: .semibold))
                    Text("\(services.warningCount)")
                }
                .foregroundStyle(services.warningCount > 0 ? Color.orange : .secondary)
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.clear.interactive(), in: .capsule)
        .help("Problems (errors and warnings from language servers)")
    }
}

/// Problems panel: every diagnostic in open files, grouped by file.
struct ProblemsView: View {
    @ObservedObject var services = LanguageServices.shared
    @EnvironmentObject var workspace: Workspace
    @State private var filter = ""
    @State private var showWarnings = true

    private var files: [(URL, [Diagnostic])] {
        services.diagnostics
            .map { url, list in
                (url, list.filter { d in
                    (showWarnings || d.severity == 1) &&
                    (filter.isEmpty || d.message.localizedCaseInsensitiveContains(filter) || url.lastPathComponent.localizedCaseInsensitiveContains(filter))
                })
            }
            .filter { !$0.1.isEmpty }
            .sorted { $0.0.path < $1.0.path }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                GlassTextField(placeholder: "Filter problems", text: $filter, symbol: "line.3.horizontal.decrease")
                    .frame(maxWidth: 280)
                Toggle("Warnings", isOn: $showWarnings).toggleStyle(.switch).controlSize(.mini)
                Spacer()
            }
            .padding(.horizontal, 12)
            let list = files
            if list.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal").font(.system(size: 26)).foregroundStyle(.green)
                    Text(services.diagnostics.isEmpty ? "No problems have been detected in open files." : "No problems match the filter.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(list, id: \.0) { url, diags in
                            HStack(spacing: 6) {
                                Image(systemName: FileIcons.symbol(for: url)).font(.system(size: 11)).foregroundStyle(.secondary)
                                Text(url.lastPathComponent).font(.system(size: 12, weight: .semibold))
                                Text(workspace.relativePath(url.deletingLastPathComponent()))
                                    .font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                                Text("\(diags.count)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .glassEffect(.clear, in: .capsule)
                            }
                            .padding(.top, 6)
                            ForEach(diags) { d in ProblemRow(diagnostic: d) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
        }
    }
}

struct ProblemRow: View {
    let diagnostic: Diagnostic
    @EnvironmentObject var workspace: Workspace
    @State private var hover = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: diagnostic.symbol).foregroundStyle(diagnostic.color).font(.system(size: 11))
            Text(diagnostic.message)
                .font(.system(size: 12))
                .lineLimit(3)
                .textSelection(.enabled)
            Spacer(minLength: 8)
            Text([diagnostic.source, diagnostic.code.map { "(\($0))" }].compactMap { $0 }.joined(separator: " "))
                .font(.system(size: 10.5)).foregroundStyle(.tertiary)
            Text("[Ln \(diagnostic.line + 1), Col \(diagnostic.character + 1)]")
                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(hover ? Color.primary.opacity(0.06) : .clear, in: .rect(cornerRadius: 6))
        .contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture {
            workspace.openFile(diagnostic.url, line: diagnostic.line + 1, column: diagnostic.character + 1)
        }
    }
}

/// Inline glass card showing problems on the cursor's line (like "error lens").
struct DiagnosticLens: View {
    @ObservedObject var document: CodeDocument
    @ObservedObject var services = LanguageServices.shared

    var body: some View {
        let onLine = services.diagnostics(for: document.url).filter { $0.line + 1 == document.cursorLine && $0.severity <= 2 }
        if !onLine.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(onLine.prefix(3)) { d in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: d.symbol).foregroundStyle(d.color)
                        Text(d.message).lineLimit(4).textSelection(.enabled)
                        if let source = d.source {
                            Text(source).foregroundStyle(.tertiary)
                        }
                    }
                    .font(.system(size: 11.5))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: 640, alignment: .leading)
            .glassEffect(.regular.tint((onLine.contains { $0.severity == 1 } ? Color.red : .orange).opacity(0.16)), in: .rect(cornerRadius: 14))
            .padding(14)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Small language-server indicator next to the language name in the status bar.
struct LanguageServerDot: View {
    @ObservedObject var document: CodeDocument
    @ObservedObject var services = LanguageServices.shared

    var body: some View {
        if let support = LanguageSupport.forLanguage(document.language.id), support.server != nil {
            let state = services.state(for: support)
            Circle()
                .fill(state.color)
                .frame(width: 6, height: 6)
                .help("\(support.name) language server: \(state.label)")
        }
    }
}

// MARK: - Settings

struct LanguagesSettingsRows: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var services = LanguageServices.shared

    var body: some View {
        SettingToggle("Error Reporting", detail: "Run language servers to show errors and warnings as you type.", isOn: $settings.lspEnabled)
        SettingToggle("Format on Save", detail: "Format with Prettier, swift-format, clang-format, ruff, or the language server.", isOn: $settings.formatOnSave)
        SettingToggle("Install Language Tools Automatically", detail: "npm-based servers and Prettier install the first time you open a matching file.", isOn: $settings.lspAutoInstall)
        Divider().padding(.vertical, 4)
            .task {
                // Keep checking while visible, to notice tools installed from a terminal.
                while !Task.isCancelled {
                    await services.refreshInstalled()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        ForEach(LanguageSupport.all) { support in
            LanguageSupportRow(support: support)
        }
        HStack {
            Text("Tools LiquidCode installs live in ~/Library/Application Support/LiquidCode/tools.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Button("Restart Servers") { services.restartAll() }.buttonStyle(.glass)
        }
        .padding(.vertical, 8)
    }
}

struct LanguageSupportRow: View {
    let support: LanguageSupport
    @ObservedObject var services = LanguageServices.shared

    var body: some View {
        let state = services.state(for: support)
        HStack(spacing: 12) {
            Image(systemName: support.symbol)
                .font(.system(size: 14))
                .frame(width: 22)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(support.name).font(.system(size: 13))
                HStack(spacing: 5) {
                    Circle().fill(state.color).frame(width: 6, height: 6)
                    Text("\(state.label) · \(details)")
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if state == .notInstalled || { if case .failed = state { return true } else { return false } }() {
                Button(installLabel) { services.install(support) }.buttonStyle(.glass).controlSize(.small)
            } else if state == .installing {
                ProgressView().controlSize(.small)
            }
            Toggle("", isOn: Binding(get: { services.isEnabled(support) }, set: { services.setEnabled(support, $0) }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .padding(.vertical, 6)
    }

    private var details: String {
        var parts: [String] = []
        if let server = support.server { parts.append(server.binary) }
        switch support.formatter {
        case .prettier: parts.append("Prettier")
        case .swiftFormat: parts.append("swift-format")
        case .clangFormat: parts.append("clang-format")
        case .python: parts.append("ruff")
        case .rustfmt: parts.append("rustfmt")
        case .server: parts.append("server formatting")
        case .none: break
        }
        return parts.joined(separator: " + ")
    }

    private var installLabel: String {
        switch support.server?.source ?? support.formatterSource {
        case .brew: "Install (Homebrew)"
        case .npm: "Install"
        case .path: "How to Install"
        default: "Install"
        }
    }
}
