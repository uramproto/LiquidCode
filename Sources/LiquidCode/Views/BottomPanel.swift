import SwiftUI

struct BottomPanel: View {
    @EnvironmentObject var workspace: Workspace
    @EnvironmentObject var terminals: TerminalManager
    @Namespace private var ns

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(PanelTab.allCases) { tab in
                            Button { workspace.panelTab = tab } label: {
                                Text(tab.title.uppercased())
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.5)
                                    .foregroundStyle(workspace.panelTab == tab ? .primary : .secondary)
                                    .padding(.horizontal, 12)
                                    .frame(height: 24)
                                    .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(workspace.panelTab == tab ? .regular.tint(.accentColor.opacity(0.25)).interactive() : .identity, in: .capsule)
                            .glassEffectID(tab.id, in: ns)
                        }
                    }
                }

                if workspace.panelTab == .terminal {
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(terminals.sessions) { s in
                                TerminalTabChip(session: s)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
                Spacer()
                if workspace.panelTab == .terminal {
                    RowIconButton(symbol: "plus", help: "New Terminal") { terminals.newSession() }
                    RowIconButton(symbol: "trash", help: "Kill Terminal") { if let id = terminals.activeID { terminals.close(id) } }
                } else if workspace.panelTab == .output {
                    RowIconButton(symbol: "trash", help: "Clear Output") { workspace.outputLog.removeAll() }
                }
                RowIconButton(symbol: "xmark", help: "Close Panel") { workspace.togglePanel() }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 4)

            switch workspace.panelTab {
            case .terminal:
                if let s = terminals.active {
                    TerminalHostView(session: s)
                        .id(s.id)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                } else {
                    Spacer()
                }
            case .problems:
                ProblemsView()
            case .output:
                OutputView()
            }
        }
        .glassPanel(cornerRadius: 20)
        .onAppear { if workspace.panelTab == .terminal { terminals.ensureSession() } }
        .onChange(of: workspace.panelTab) { _, t in if t == .terminal { terminals.ensureSession() } }
    }
}

struct TerminalTabChip: View {
    @ObservedObject var session: TerminalSession
    @EnvironmentObject var terminals: TerminalManager

    var body: some View {
        let active = terminals.activeID == session.id
        HStack(spacing: 5) {
            Image(systemName: "terminal").font(.system(size: 10))
            Text(session.title).font(.system(size: 11)).lineLimit(1)
            if !session.isRunning { Text("(exited)").font(.system(size: 10)).foregroundStyle(.tertiary) }
        }
        .foregroundStyle(active ? .primary : .secondary)
        .padding(.horizontal, 10)
        .frame(height: 22)
        .background(active ? Color.primary.opacity(0.08) : .clear, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { terminals.activeID = session.id }
    }
}

struct OutputView: View {
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(workspace.outputLog.enumerated()), id: \.offset) { i, line in
                        Text(line)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(line.contains("ERROR") ? .red : .primary)
                            .textSelection(.enabled)
                            .id(i)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: workspace.outputLog.count) { _, n in proxy.scrollTo(n - 1, anchor: .bottom) }
        }
    }
}
