import SwiftUI

struct SidebarView: View {
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            switch workspace.sidebarSection {
            case .explorer, .claude: ExplorerView()
            case .search: SearchSidebarView()
            case .sourceControl: SourceControlView()
            case .extensions: ExtensionsSidebarView()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassPanel()
    }
}

struct SidebarTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

// MARK: - Explorer

struct ExplorerView: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        SidebarTitle(title: "Explorer") {
            if let root = workspace.rootURL {
                RowIconButton(symbol: "doc.badge.plus", help: "New File") { workspace.newUntitledFile(in: targetDirectory ?? root) }
                RowIconButton(symbol: "folder.badge.plus", help: "New Folder") { workspace.newFolder(in: targetDirectory ?? root) }
                RowIconButton(symbol: "arrow.clockwise", help: "Refresh") { workspace.refreshTree() }
                RowIconButton(symbol: "rectangle.compress.vertical", help: "Collapse All") {
                    workspace.rootNode?.children?.forEach { $0.collapseAll() }
                }
            }
        }
        if let root = workspace.rootNode {
            OpenEditorsSection()
            SectionHeader(title: root.name)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    FileTreeChildren(node: root, depth: 0)
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)
            .contextMenu { ExplorerContextMenu(url: root.url, isDirectory: true) }
        } else {
            NoFolderView()
        }
    }

    private var targetDirectory: URL? {
        guard let sel = workspace.selectedFileURL else { return nil }
        var dir: ObjCBool = false
        FileManager.default.fileExists(atPath: sel.path, isDirectory: &dir)
        return dir.boolValue ? sel : sel.deletingLastPathComponent()
    }
}

struct NoFolderView: View {
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        VStack(spacing: 14) {
            Text("You have not yet opened a folder.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { workspace.promptOpenFolder() } label: {
                Label("Open Folder", systemImage: "folder").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            Button { workspace.showCloneSheet = true } label: {
                Label("Clone Repository", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            if !workspace.recentFolders.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recent").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(workspace.recentFolders.prefix(6), id: \.self) { url in
                        Button { workspace.openFolder(url) } label: {
                            Label(url.lastPathComponent, systemImage: "clock").font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            }
            Spacer()
        }
        .padding(16)
    }
}

struct OpenEditorsSection: View {
    @EnvironmentObject var workspace: Workspace
    @AppStorage("explorer.openEditorsExpanded") private var expanded = false

    var body: some View {
        let tabs = workspace.tabs.filter { $0.url != nil }
        if !tabs.isEmpty {
            Button { withAnimation(.smooth) { expanded.toggle() } } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    SectionHeader(title: "Open Editors").padding(.leading, -12)
                }
                .padding(.leading, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if expanded {
                VStack(spacing: 1) {
                    ForEach(tabs) { tab in
                        OpenEditorRow(tab: tab)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
        }
    }
}

struct OpenEditorRow: View {
    @ObservedObject var tab: EditorTab
    @EnvironmentObject var workspace: Workspace
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: tab.icon).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Text(tab.title).font(.system(size: 12.5)).lineLimit(1)
            Spacer()
            if hover {
                RowIconButton(symbol: "xmark", help: "Close") { workspace.closeTab(tab.id) }
            } else if let doc = tab.document {
                DirtyDot(document: doc)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(hover ? Color.primary.opacity(0.06) : .clear, in: .rect(cornerRadius: 7))
        .glassChip(selected: workspace.activeTabID == tab.id, cornerRadius: 7)
        .contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture { workspace.activeTabID = tab.id }
    }
}

struct DirtyDot: View {
    @ObservedObject var document: CodeDocument
    var body: some View {
        Circle().fill(document.isDirty ? Color.primary.opacity(0.7) : .clear).frame(width: 7, height: 7)
    }
}

struct FileTreeChildren: View {
    @ObservedObject var node: FileNode
    let depth: Int

    var body: some View {
        ForEach(node.children ?? []) { child in
            FileTreeBranch(node: child, depth: depth)
        }
    }
}

/// A row plus its expanded children. Observes its own node so expanding
/// or collapsing a folder redraws just this branch.
struct FileTreeBranch: View {
    @ObservedObject var node: FileNode
    let depth: Int

    var body: some View {
        FileTreeRow(node: node, depth: depth)
        if node.isDirectory && node.isExpanded {
            FileTreeChildren(node: node, depth: depth + 1)
        }
    }
}

struct FileTreeRow: View {
    @ObservedObject var node: FileNode
    let depth: Int
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var git: GitViewModel
    @State private var hover = false
    @State private var dropTarget = false

    var body: some View {
        let selected = workspace.selectedFileURL == node.url
        let deco = git.decoration(for: node.url)
        HStack(spacing: 5) {
            if node.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(node.isExpanded ? 90 : 0))
                    .frame(width: 12)
            } else {
                Color.clear.frame(width: 12)
            }
            Image(systemName: node.isDirectory ? (node.isExpanded ? "folder.fill" : "folder") : FileIcons.symbol(for: node.url))
                .font(.system(size: 12))
                .foregroundStyle(node.isDirectory ? Color.accentColor.opacity(0.85) : .secondary)
                .frame(width: 16)
            Text(node.name)
                .font(.system(size: 12.5))
                .foregroundStyle(decoColor(deco) ?? .primary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if let deco {
                Text(String(deco))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(decoColor(deco) ?? .secondary)
                    .padding(.trailing, 4)
            }
        }
        .padding(.leading, CGFloat(depth) * 14 + 4)
        .frame(height: 24)
        .background(dropTarget ? Color.accentColor.opacity(0.2) : (hover && !selected ? Color.primary.opacity(0.06) : .clear), in: .rect(cornerRadius: 7))
        .glassChip(selected: selected, cornerRadius: 7)
        .contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture {
            workspace.selectedFileURL = node.url
            if node.isDirectory {
                withAnimation(.smooth(duration: 0.2)) { node.toggle(showHidden: settings.showHiddenFiles) }
            } else {
                workspace.openFile(node.url)
            }
        }
        .contextMenu { ExplorerContextMenu(url: node.url, isDirectory: node.isDirectory) }
        .draggable(node.url)
        .dropDestination(for: URL.self) { urls, _ in
            guard node.isDirectory else { return false }
            for url in urls where url != node.url && !node.url.path.hasPrefix(url.path + "/") {
                try? FileManager.default.moveItem(at: url, to: node.url.appendingPathComponent(url.lastPathComponent))
            }
            workspace.refreshTree()
            return true
        } isTargeted: { dropTarget = $0 && node.isDirectory }
    }

    private func decoColor(_ c: Character?) -> Color? {
        switch c {
        case "M": .orange
        case "U", "A", "?": .green
        case "D": .red
        case "R": .teal
        case "•": .orange.opacity(0.8)
        default: nil
        }
    }
}

struct ExplorerContextMenu: View {
    let url: URL
    let isDirectory: Bool
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        let dir = isDirectory ? url : url.deletingLastPathComponent()
        Button("New File…") { workspace.newUntitledFile(in: dir) }
        Button("New Folder…") { workspace.newFolder(in: dir) }
        Divider()
        if !isDirectory {
            Button("Open") { workspace.openFile(url) }
        }
        Button("Reveal in Finder") { workspace.revealInFinder(url) }
        Button("Open in Integrated Terminal") {
            workspace.terminals.run("cd '\(dir.path.replacingOccurrences(of: "'", with: "'\\''"))'")
        }
        Divider()
        Button("Copy Path") { workspace.copyPath(url, relative: false) }
        Button("Copy Relative Path") { workspace.copyPath(url, relative: true) }
        if url != workspace.rootURL {
            Divider()
            Button("Rename…") { workspace.rename(url) }
            Button("Move to Trash", role: .destructive) { workspace.moveToTrash(url) }
        }
    }
}
