import SwiftUI

struct SearchSidebarView: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var search: SearchViewModel
    @State private var showReplace = false
    @State private var collapsed: Set<URL> = []
    @FocusState private var focused: Bool

    var body: some View {
        SidebarTitle(title: "Search") {
            RowIconButton(symbol: "arrow.clockwise", help: "Refresh") { search.run() }
            RowIconButton(symbol: "rectangle.compress.vertical", help: "Collapse All") {
                collapsed = Set(search.results.map(\.url))
            }
        }
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 4) {
                Button { withAnimation(.smooth) { showReplace.toggle() } } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(showReplace ? 90 : 0))
                        .frame(width: 14, height: 30)
                }
                .buttonStyle(.plain)
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        TextField("Search", text: $search.query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .focused($focused)
                            .onSubmit { search.run() }
                            .onChange(of: search.query) { search.debouncedRun() }
                        Toggle("Aa", isOn: $search.caseSensitive).toggleStyle(OptionToggleStyle(help: "Match Case"))
                        Toggle("ab", isOn: $search.wholeWord).toggleStyle(OptionToggleStyle(help: "Match Whole Word", underline: true))
                        Toggle(".*", isOn: $search.useRegex).toggleStyle(OptionToggleStyle(help: "Use Regular Expression"))
                    }
                    .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 5)
                    .glassEffect(.clear.interactive(), in: .rect(cornerRadius: 10))
                    if showReplace {
                        HStack(spacing: 4) {
                            TextField("Replace", text: $search.replacement)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5))
                            RowIconButton(symbol: "arrow.2.squarepath", help: "Replace All") { confirmReplace() }
                        }
                        .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 5)
                        .glassEffect(.clear.interactive(), in: .rect(cornerRadius: 10))
                    }
                    GlassTextField(placeholder: "files to include (e.g. *.swift, *.ts)", text: $search.includeGlob) { search.run() }
                }
            }
            .onChange(of: search.caseSensitive) { search.run() }
            .onChange(of: search.wholeWord) { search.run() }
            .onChange(of: search.useRegex) { search.run() }

            HStack {
                if search.isSearching {
                    ProgressView().controlSize(.small)
                    Text("Searching…")
                } else if let err = search.errorText {
                    Text(err).foregroundStyle(.red)
                } else if !search.query.isEmpty {
                    Text("\(search.totalMatches) results in \(search.results.count) files")
                }
                Spacer()
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .onAppear { focused = true }

        if workspace.rootURL == nil {
            Text("Open a folder to search its files.")
                .font(.system(size: 12)).foregroundStyle(.secondary).padding()
            Spacer()
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(search.results) { file in
                        SearchFileRow(file: file, collapsed: collapsed.contains(file.url)) {
                            if collapsed.contains(file.url) { collapsed.remove(file.url) } else { collapsed.insert(file.url) }
                        }
                        if !collapsed.contains(file.url) {
                            ForEach(file.matches) { match in
                                SearchMatchRow(match: match) {
                                    workspace.openFile(file.url, line: match.line, column: match.column)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
        }
    }

    private func confirmReplace() {
        let alert = NSAlert()
        alert.messageText = "Replace \(search.totalMatches) occurrences across \(search.results.count) files with “\(search.replacement)”?"
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { search.replaceAll() }
    }
}

struct OptionToggleStyle: ToggleStyle {
    let help: String
    var underline = false

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .underline(underline)
                .frame(width: 24, height: 20)
                .foregroundStyle(configuration.isOn ? Color.primary : .secondary)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(configuration.isOn ? .regular.tint(.accentColor.opacity(0.5)).interactive() : .identity, in: .rect(cornerRadius: 6))
        .help(help)
    }
}

struct SearchFileRow: View {
    let file: SearchFileResult
    let collapsed: Bool
    let toggle: () -> Void
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .frame(width: 12)
                Image(systemName: FileIcons.symbol(for: file.url)).font(.system(size: 11)).foregroundStyle(.secondary)
                Text(file.url.lastPathComponent).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Text(workspace.relativePath(file.url.deletingLastPathComponent()))
                    .font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                Spacer()
                Text("\(file.matches.count)")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .glassEffect(.clear, in: .capsule)
            }
            .frame(height: 24)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct SearchMatchRow: View {
    let match: SearchMatch
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            highlighted
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)
                .padding(.leading, 32)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                .background(hover ? Color.primary.opacity(0.06) : .clear, in: .rect(cornerRadius: 6))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Line \(match.line)")
    }

    private var highlighted: Text {
        let chars = Array(match.preview)
        let lower = min(match.matchRange.lowerBound, chars.count)
        let upper = min(match.matchRange.upperBound, chars.count)
        let pre = String(chars[0..<lower])
        let hit = String(chars[lower..<upper])
        let post = String(chars[upper...])
        var preAttr = AttributedString(pre)
        preAttr.foregroundColor = .secondary
        var hitAttr = AttributedString(hit)
        hitAttr.backgroundColor = Color.accentColor.opacity(0.35)
        hitAttr.foregroundColor = .primary
        var postAttr = AttributedString(post)
        postAttr.foregroundColor = .secondary
        return Text(preAttr + hitAttr + postAttr)
    }
}
