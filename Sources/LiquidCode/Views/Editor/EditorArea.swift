import SwiftUI
import AVKit
import PDFKit
import MarkdownUI
import Combine

struct EditorArea: View {
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        VStack(spacing: 6) {
            if !workspace.tabs.isEmpty {
                TabBar()
            }
            ZStack {
                if let tab = workspace.activeTab {
                    VStack(spacing: 0) {
                        if tab.url != nil || tab.document != nil {
                            Breadcrumbs(tab: tab)
                        }
                        TabContentView(tab: tab)
                            .id(tab.id)
                    }
                } else {
                    EmptyEditorView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassPanel(cornerRadius: 22)
        }
    }
}

// MARK: - Tabs

struct TabBar: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var extensions: ExtensionManager
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    GlassEffectContainer(spacing: 4) {
                        HStack(spacing: 4) {
                            ForEach(workspace.tabs) { tab in
                                TabChip(tab: tab, namespace: ns)
                                    .id(tab.id)
                            }
                        }
                        .padding(.vertical, 2)
                        .padding(.horizontal, 2)
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: workspace.activeTabID) { _, id in
                    withAnimation(.smooth) { proxy.scrollTo(id) }
                }
            }
            if let doc = workspace.activeDocument {
                EditorActions(document: doc)
            }
        }
        .frame(height: 34)
    }
}

struct TabChip: View {
    @ObservedObject var tab: EditorTab
    let namespace: Namespace.ID
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var settings: AppSettings
    @State private var hover = false

    var body: some View {
        let active = workspace.activeTabID == tab.id
        HStack(spacing: 6) {
            Image(systemName: tab.icon)
                .font(.system(size: 11))
                .foregroundStyle(active ? Color.accentColor : .secondary)
            Text(tab.title)
                .font(.system(size: 12, weight: active ? .semibold : .regular))
                .lineLimit(1)
                .foregroundStyle(active ? .primary : .secondary)
            ZStack {
                if let doc = tab.document {
                    TabDirtyIndicator(document: doc, hover: hover) { workspace.closeTab(tab.id) }
                } else {
                    closeButton.opacity(hover || active ? 1 : 0)
                }
            }
            .frame(width: 16, height: 16)
        }
        .padding(.leading, 12)
        .padding(.trailing, 7)
        .frame(height: 30)
        .contentShape(.capsule)
        .glassEffect(active ? .regular.tint(settings.glassTint.color.opacity(0.3)).interactive() : .regular.interactive(), in: .capsule)
        .glassEffectID(tab.id, in: namespace)
        .onHover { hover = $0 }
        .onTapGesture { workspace.activeTabID = tab.id }
        .simultaneousGesture(TapGesture().modifiers(.command).onEnded { workspace.closeTab(tab.id) })
        .help(tab.url.map { workspace.relativePath($0) } ?? tab.title)
        .draggable(tab.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let s = items.first, let id = UUID(uuidString: s) else { return false }
            withAnimation(.smooth) { workspace.moveTab(id, before: tab.id) }
            return true
        }
        .contextMenu {
            Button("Close") { workspace.closeTab(tab.id) }
            Button("Close Others") { workspace.closeOtherTabs(tab.id) }
            Button("Close All") { workspace.closeAllTabs() }
            if let url = tab.url {
                Divider()
                Button("Reveal in Explorer") { workspace.activeTabID = tab.id; workspace.revealActiveInExplorer() }
                Button("Reveal in Finder") { workspace.revealInFinder(url) }
                Button("Copy Path") { workspace.copyPath(url, relative: false) }
                Button("Copy Relative Path") { workspace.copyPath(url, relative: true) }
            }
        }
    }

    private var closeButton: some View {
        Button { workspace.closeTab(tab.id) } label: {
            Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).frame(width: 16, height: 16).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }
}

struct TabDirtyIndicator: View {
    @ObservedObject var document: CodeDocument
    let hover: Bool
    let close: () -> Void

    var body: some View {
        if document.isDirty && !hover {
            Circle().fill(Color.primary.opacity(0.75)).frame(width: 7, height: 7)
        } else {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).frame(width: 16, height: 16).contentShape(.circle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(hover ? 1 : 0.0001)
        }
    }
}

struct EditorActions: View {
    @ObservedObject var document: CodeDocument
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var extensions: ExtensionManager
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                if document.language == .markdown && extensions.isInstalled(ExtensionManager.markdownID) {
                    GlassIconButton(symbol: "eye", help: "Open Preview", size: 28) { workspace.openMarkdownPreview() }
                }
                if extensions.isInstalled(ExtensionManager.claudeID) {
                    GlassIconButton(symbol: "sparkle", help: "Ask Claude about this file", size: 28) { ClaudeChat.shared.askAboutSelection() }
                }
                if LanguageServices.shared.canFormat(document) {
                    GlassIconButton(symbol: "wand.and.sparkles", help: "Format Document (⇧⌥F)", size: 28) {
                        workspace.formatActive()
                    }
                }
                GlassIconButton(symbol: settings.wordWrap ? "text.alignleft" : "arrow.turn.down.left", help: "Toggle Word Wrap (⌥Z)", size: 28) {
                    settings.wordWrap.toggle()
                }
            }
        }
    }
}

// MARK: - Breadcrumbs

struct Breadcrumbs: View {
    @ObservedObject var tab: EditorTab
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        let url = tab.url ?? {
            if case .markdownPreview(let d) = tab.content { return d.url }
            return nil
        }()
        if let url {
            let parts = workspace.relativePath(url).split(separator: "/").map(String.init)
            HStack(spacing: 3) {
                ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                    if i > 0 { Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(.tertiary) }
                    if i == parts.count - 1 {
                        Image(systemName: FileIcons.symbol(for: url)).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Text(part).font(.system(size: 11.5)).foregroundStyle(i == parts.count - 1 ? .primary : .secondary)
                }
                Spacer()
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.top, 9)
            .padding(.bottom, 3)
        }
    }
}

// MARK: - Content

struct TabContentView: View {
    @ObservedObject var tab: EditorTab

    var body: some View {
        switch tab.content {
        case .code(let doc):
            CodeEditorView(document: doc)
                .overlay(alignment: .bottomTrailing) { DiagnosticLens(document: doc) }
        case .image(let url): ImageViewer(url: url)
        case .media(let url): MediaPlayerView(url: url)
        case .pdf(let url): PDFViewer(url: url)
        case .binary(let url): BinaryFileView(url: url)
        case .markdownPreview(let doc): MarkdownPreview(document: doc)
        case .diff(_, let path, let diff): DiffView(path: path, diff: diff)
        case .welcome: WelcomeView()
        case .settings: SettingsView()
        case .extensionDetail(let id): ExtensionDetailView(id: id)
        }
    }
}

struct EmptyEditorView: View {
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(.quaternary)
            VStack(alignment: .trailing, spacing: 8) {
                ShortcutHint(label: "Show All Commands", keys: "⇧⌘P")
                ShortcutHint(label: "Go to File", keys: "⌘P")
                ShortcutHint(label: "Find in Files", keys: "⇧⌘F")
                ShortcutHint(label: "Toggle Terminal", keys: "⌃`")
                ShortcutHint(label: "Open Folder", keys: "⌘O")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ShortcutHint: View {
    let label: String
    let keys: String
    var body: some View {
        HStack(spacing: 14) {
            Text(label).font(.system(size: 12.5)).foregroundStyle(.secondary)
            Text(keys)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .glassEffect(.clear, in: .capsule)
                .frame(minWidth: 60, alignment: .leading)
        }
    }
}

// MARK: - Media

struct ImageViewer: View {
    let url: URL
    @State private var zoom: CGFloat = 1
    @State private var image: NSImage?

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView([.horizontal, .vertical]) {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(zoom > 2 ? .none : .high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: image.size.width * zoom, height: image.size.height * zoom)
                        .background(CheckerboardBackground())
                        .padding(40)
                }
            }
            .defaultScrollAnchor(.center)
            .gesture(MagnifyGesture().onChanged { zoom = max(0.05, min(32, $0.magnification)) })

            if let image {
                HStack(spacing: 12) {
                    Button { zoom = max(0.05, zoom / 1.25) } label: { Image(systemName: "minus.magnifyingglass") }
                    Text("\(Int(zoom * 100))%").font(.system(size: 11.5, weight: .medium)).frame(width: 46)
                    Button { zoom = min(32, zoom * 1.25) } label: { Image(systemName: "plus.magnifyingglass") }
                    Divider().frame(height: 14)
                    Button("Actual Size") { zoom = 1 }
                    Text("\(Int(image.size.width)) × \(Int(image.size.height))").font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0), countStyle: .file))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.bottom, 14)
            }
        }
        .onAppear {
            image = NSImage(contentsOf: url)
            if let s = image?.size, s.width > 1200 { zoom = 1200 / s.width }
        }
    }
}

struct CheckerboardBackground: View {
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = 10
            for y in stride(from: 0, to: size.height, by: s) {
                for x in stride(from: 0, to: size.width, by: s) where (Int(x / s) + Int(y / s)) % 2 == 0 {
                    ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)), with: .color(.primary.opacity(0.06)))
                }
            }
        }
    }
}

struct MediaPlayerView: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VStack(spacing: 12) {
            if let player {
                if FileKind.of(url) == .audio {
                    Image(systemName: "waveform")
                        .font(.system(size: 80, weight: .light))
                        .foregroundStyle(.secondary)
                        .symbolEffect(.variableColor.iterative, isActive: true)
                    Text(url.lastPathComponent).font(.headline)
                    VideoPlayer(player: player).frame(height: 60).clipShape(.rect(cornerRadius: 14))
                        .padding(.horizontal, 60)
                } else {
                    VideoPlayer(player: player)
                        .clipShape(.rect(cornerRadius: 16))
                        .padding(20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { player = AVPlayer(url: url) }
        .onDisappear { player?.pause() }
    }
}

struct PDFViewer: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.document = PDFDocument(url: url)
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = .clear
        return v
    }
    func updateNSView(_ nsView: PDFView, context: Context) {}
}

struct BinaryFileView: View {
    let url: URL
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.zipper").font(.system(size: 48)).foregroundStyle(.secondary)
            Text("This file is binary or uses an unsupported text encoding.").foregroundStyle(.secondary)
            HStack {
                Button("Open Anyway as Text") {
                    let tab = EditorTab(.code(CodeDocument(url: url)))
                    if let i = workspace.tabs.firstIndex(where: { $0.url == url }) {
                        workspace.tabs[i] = tab
                        workspace.activeTabID = tab.id
                    }
                }
                .buttonStyle(.glass)
                Button("Open with Default App") { NSWorkspace.shared.open(url) }
                    .buttonStyle(.glassProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MarkdownPreview: View {
    let document: CodeDocument
    @State private var text = ""
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            Markdown(text, baseURL: document.url.deletingLastPathComponent())
                .markdownTheme(.gitHub.text { BackgroundColor(nil) })
                .textSelection(.enabled)
                .padding(28)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .onAppear { text = document.text }
        .onReceive(timer) { _ in if text != document.text { text = document.text } }
    }
}

// MARK: - Diff

struct DiffView: View {
    let path: String
    let diff: String
    @EnvironmentObject var workspace: Workspace

    private struct Line: Identifiable {
        let id: Int
        let text: String
        let kind: Kind
        let oldNo: Int?
        let newNo: Int?
        enum Kind { case add, remove, hunk, meta, context }
    }

    private var lines: [Line] {
        var out: [Line] = []
        var oldNo = 0, newNo = 0
        for (i, raw) in diff.components(separatedBy: "\n").enumerated() {
            if raw.hasPrefix("@@") {
                // @@ -a,b +c,d @@
                let parts = raw.split(separator: " ")
                if parts.count > 2 {
                    oldNo = Int(parts[1].dropFirst().split(separator: ",").first ?? "") ?? 0
                    newNo = Int(parts[2].dropFirst().split(separator: ",").first ?? "") ?? 0
                }
                out.append(Line(id: i, text: raw, kind: .hunk, oldNo: nil, newNo: nil))
            } else if raw.hasPrefix("+++") || raw.hasPrefix("---") || raw.hasPrefix("diff ") || raw.hasPrefix("index ") || raw.hasPrefix("new file") || raw.hasPrefix("deleted file") || raw.hasPrefix("similarity") || raw.hasPrefix("rename ") || raw.hasPrefix("commit ") || raw.hasPrefix("Author:") || raw.hasPrefix("Date:") {
                out.append(Line(id: i, text: raw, kind: .meta, oldNo: nil, newNo: nil))
            } else if raw.hasPrefix("+") {
                out.append(Line(id: i, text: String(raw.dropFirst()), kind: .add, oldNo: nil, newNo: newNo)); newNo += 1
            } else if raw.hasPrefix("-") {
                out.append(Line(id: i, text: String(raw.dropFirst()), kind: .remove, oldNo: oldNo, newNo: nil)); oldNo += 1
            } else if raw.hasPrefix(" ") {
                out.append(Line(id: i, text: String(raw.dropFirst()), kind: .context, oldNo: oldNo, newNo: newNo)); oldNo += 1; newNo += 1
            } else {
                out.append(Line(id: i, text: raw, kind: .meta, oldNo: nil, newNo: nil))
            }
        }
        return out
    }

    var body: some View {
        let all = lines
        let added = all.filter { $0.kind == .add }.count
        let removed = all.filter { $0.kind == .remove }.count
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "plusminus").foregroundStyle(.secondary)
                Text(path.hasPrefix("commit:") ? "Commit \(path.dropFirst(7))" : path).font(.system(size: 12, weight: .medium))
                Text("+\(added)").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(.green)
                Text("−\(removed)").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(.red)
                Spacer()
                if !path.hasPrefix("commit:"), let root = workspace.rootURL {
                    Button("Open File") { workspace.openFile(root.appendingPathComponent(path)) }
                        .buttonStyle(.glass).controlSize(.small)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(all) { line in
                        HStack(spacing: 0) {
                            Text(line.oldNo.map(String.init) ?? "").frame(width: 44, alignment: .trailing).foregroundStyle(.tertiary)
                            Text(line.newNo.map(String.init) ?? "").frame(width: 44, alignment: .trailing).foregroundStyle(.tertiary)
                            Text(line.kind == .add ? " + " : line.kind == .remove ? " − " : "   ")
                                .foregroundStyle(line.kind == .add ? .green : line.kind == .remove ? .red : .secondary)
                            Text(line.text.isEmpty ? " " : line.text)
                                .foregroundStyle(line.kind == .hunk ? Color.accentColor : line.kind == .meta ? .secondary : .primary)
                                .fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 19)
                        .background(background(line.kind))
                        .textSelection(.enabled)
                    }
                }
                .padding(.bottom, 12)
            }
        }
    }

    private func background(_ kind: Line.Kind) -> Color {
        switch kind {
        case .add: .green.opacity(0.14)
        case .remove: .red.opacity(0.14)
        case .hunk: .accentColor.opacity(0.08)
        default: .clear
        }
    }
}
