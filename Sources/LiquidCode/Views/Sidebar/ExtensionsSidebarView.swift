import SwiftUI

struct ExtensionsSidebarView: View {
    @EnvironmentObject var extensions: ExtensionManager
    @EnvironmentObject var workspace: Workspace
    @State private var query = ""

    private var filtered: [ExtensionInfo] {
        guard !query.isEmpty else { return extensions.catalog }
        return extensions.catalog.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.summary.localizedCaseInsensitiveContains(query) || $0.publisher.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        SidebarTitle(title: "Extensions") { EmptyView() }
        GlassTextField(placeholder: "Search Extensions", text: $query, symbol: "magnifyingglass")
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                let installed = filtered.filter { extensions.isInstalled($0.id) }
                let available = filtered.filter { !extensions.isInstalled($0.id) }
                if !installed.isEmpty {
                    SectionHeader(title: "Installed")
                    ForEach(installed) { ExtensionRow(info: $0) }
                }
                if !available.isEmpty {
                    SectionHeader(title: "Recommended")
                    ForEach(available) { ExtensionRow(info: $0) }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
    }
}

struct ExtensionIcon: View {
    let info: ExtensionInfo
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: info.symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: info.colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: size * 0.26))
            .glassEffect(.clear, in: .rect(cornerRadius: size * 0.26))
    }
}

struct ExtensionRow: View {
    let info: ExtensionInfo
    @EnvironmentObject var extensions: ExtensionManager
    @EnvironmentObject var workspace: Workspace
    @State private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ExtensionIcon(info: info)
            VStack(alignment: .leading, spacing: 3) {
                Text(info.name).font(.system(size: 12.5, weight: .semibold))
                Text(info.summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                HStack {
                    Text(info.publisher).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.tertiary)
                    Spacer()
                    InstallButton(id: info.id, small: true)
                }
            }
        }
        .padding(8)
        .background(hover ? Color.primary.opacity(0.05) : .clear, in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture { workspace.openSpecial(.extensionDetail(info.id)) }
    }
}

struct InstallButton: View {
    let id: String
    var small = false
    @EnvironmentObject var extensions: ExtensionManager

    var body: some View {
        Group {
            if extensions.installing.contains(id) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Installing…")
                }
                .font(.system(size: small ? 11 : 12.5, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .glassEffect(.regular, in: .capsule)
            } else if extensions.isInstalled(id) {
                Button("Uninstall", role: .destructive) { extensions.uninstall(id) }
                    .buttonStyle(.glass)
            } else {
                Button("Install") { extensions.install(id) }
                    .buttonStyle(.glassProminent)
            }
        }
        .controlSize(small ? .small : .large)
    }
}
