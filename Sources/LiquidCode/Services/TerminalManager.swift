import SwiftUI
import AppKit
import SwiftTerm

/// One shell session. The terminal view is kept alive across SwiftUI updates.
@MainActor
final class TerminalSession: ObservableObject, Identifiable {
    let id = UUID()
    @Published var title: String
    @Published var isRunning = true
    let view: LocalProcessTerminalView
    private let delegate: SessionDelegate

    init(directory: URL?, index: Int) {
        title = "zsh \(index)"
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 300))
        delegate = SessionDelegate()
        delegate.session = self
        view.processDelegate = delegate
        applyAppearance()
        let shell = ShellEnvironment.shared.shell
        title = (shell as NSString).lastPathComponent
        var env = ShellEnvironment.shared.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "LiquidCode"
        view.startProcess(executable: shell, args: ["-l"],
                          environment: env.map { "\($0.key)=\($0.value)" },
                          execName: "-" + (shell as NSString).lastPathComponent,
                          currentDirectory: (directory ?? URL(fileURLWithPath: NSHomeDirectory())).path)
    }

    func applyAppearance() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        view.font = NSFont.monospacedSystemFont(ofSize: CGFloat(AppSettings.shared.fontSize), weight: .regular)
        view.nativeForegroundColor = dark ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.12, alpha: 1)
        view.nativeBackgroundColor = .clear
        view.backgroundOpacity = 0
        view.caretColor = NSColor.controlAccentColor
        view.optionAsMetaKey = true
        view.wantsLayer = true
        view.layer?.backgroundColor = .clear
    }

    func send(_ text: String) { view.send(txt: text) }

    func terminate() { view.terminate() }

    final class SessionDelegate: LocalProcessTerminalViewDelegate {
        weak var session: TerminalSession?
        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
            let t = title
            DispatchQueue.main.async { if !t.isEmpty { self.session?.title = t } }
        }
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func processTerminated(source: TerminalView, exitCode: Int32?) {
            DispatchQueue.main.async { self.session?.isRunning = false }
        }
    }
}

@MainActor
final class TerminalManager: ObservableObject {
    @Published var sessions: [TerminalSession] = []
    @Published var activeID: TerminalSession.ID?
    private var root: URL?
    private var counter = 0

    var active: TerminalSession? { sessions.first { $0.id == activeID } }

    func setRoot(_ url: URL?) { root = url }

    func ensureSession() {
        if sessions.isEmpty { newSession() }
    }

    func newSession() {
        counter += 1
        let s = TerminalSession(directory: root, index: counter)
        sessions.append(s)
        activeID = s.id
    }

    func close(_ id: TerminalSession.ID) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[i].terminate()
        sessions.remove(at: i)
        if activeID == id { activeID = sessions.last?.id }
    }

    /// Runs a command in the active terminal (opening the panel if needed).
    func run(_ command: String) {
        Workspace.shared.showPanel = true
        Workspace.shared.panelTab = .terminal
        ensureSession()
        active?.send(command + "\n")
    }
}

struct TerminalHostView: NSViewRepresentable {
    @ObservedObject var session: TerminalSession

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        attach(to: container)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if session.view.superview !== nsView {
            nsView.subviews.forEach { $0.removeFromSuperview() }
            attach(to: nsView)
        }
    }

    private func attach(to container: NSView) {
        let tv = session.view
        tv.removeFromSuperview()
        tv.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(tv)
        NSLayoutConstraint.activate([
            tv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            tv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            tv.topAnchor.constraint(equalTo: container.topAnchor),
            tv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        DispatchQueue.main.async { tv.window?.makeFirstResponder(tv) }
    }
}
