import SwiftUI
import Combine

struct Diagnostic: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let line: Int       // 0-based, as in LSP
    let character: Int  // UTF-16 offset, matches NSString
    let endLine: Int
    let endCharacter: Int
    let severity: Int   // 1 error, 2 warning, 3 info, 4 hint
    let message: String
    let source: String?
    let code: String?

    var symbol: String {
        switch severity {
        case 1: "xmark.circle.fill"
        case 2: "exclamationmark.triangle.fill"
        default: "info.circle.fill"
        }
    }

    var color: Color {
        switch severity {
        case 1: .red
        case 2: .orange
        default: .blue
        }
    }
}

enum ServerState: Equatable {
    case checking
    case notInstalled
    case installing
    case installed
    case starting
    case running
    case failed(String)

    var label: String {
        switch self {
        case .checking: "Checking…"
        case .notInstalled: "Not installed"
        case .installing: "Installing…"
        case .installed: "Ready"
        case .starting: "Starting…"
        case .running: "Running"
        case .failed(let m): m
        }
    }

    var color: Color {
        switch self {
        case .running, .installed: .green
        case .starting, .installing: .yellow
        case .checking, .notInstalled: .secondary
        case .failed: .red
        }
    }
}

/// Built-in language intelligence: runs language servers for diagnostics and
/// formats documents with the right formatter for each language.
@MainActor
final class LanguageServices: ObservableObject {
    static let shared = LanguageServices()

    @Published private(set) var diagnostics: [URL: [Diagnostic]] = [:]
    @Published private(set) var states: [String: ServerState] = [:]
    @Published private(set) var formatting: Set<URL> = []
    /// Whether each language's tools were found, by support ID. Filled in by `refreshInstalled()`.
    @Published private var installed: [String: Bool] = [:]

    private final class Server {
        let support: LanguageSupport
        let client: LSPClient
        var capabilities: [String: Any] = [:]
        var ready = false
        var queued: [() -> Void] = []
        init(support: LanguageSupport, client: LSPClient) {
            self.support = support
            self.client = client
        }
    }

    private struct OpenDocument {
        let supportID: String
        var version: Int
    }

    private var servers: [String: Server] = [:]
    private var open: [URL: OpenDocument] = [:]
    private var changeWork: [URL: DispatchWorkItem] = [:]
    private var autoInstallAttempted: Set<String> = []
    private var repairAttempted: Set<String> = []
    private var cancellables = Set<AnyCancellable>()
    private var root: URL?

    private var settings: AppSettings { .shared }

    var errorCount: Int { diagnostics.values.reduce(0) { $0 + $1.filter { $0.severity == 1 }.count } }
    var warningCount: Int { diagnostics.values.reduce(0) { $0 + $1.filter { $0.severity == 2 }.count } }

    func start() {
        Workspace.shared.$tabs
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.syncOpenDocuments() }
            .store(in: &cancellables)
        Workspace.shared.$rootURL
            .removeDuplicates()
            .sink { [weak self] url in self?.workspaceChanged(url) }
            .store(in: &cancellables)
        settings.$lspEnabled
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] on in
                if on { self?.syncOpenDocuments() } else { self?.stopAll() }
            }
            .store(in: &cancellables)
    }

    // MARK: Status

    func state(for support: LanguageSupport) -> ServerState {
        if let s = states[support.id] { return s }
        guard let found = installed[support.id] else { return .checking }
        return found ? .installed : .notInstalled
    }

    /// Looks up every language's tools off the main thread, since that can launch processes.
    func refreshInstalled() async {
        let root = self.root
        let found = await Task.detached(priority: .userInitiated) {
            var found: [String: Bool] = [:]
            for support in LanguageSupport.all { found[support.id] = Self.isInstalled(support, root: root) }
            return found
        }.value
        // If the folder changed meanwhile, `workspaceChanged` has started a newer lookup.
        guard root == self.root, found != installed else { return }
        installed = found
    }

    nonisolated private static func isInstalled(_ support: LanguageSupport, root: URL?) -> Bool {
        guard let spec = support.server else { return formatterAvailable(support, root: root) }
        return LanguageTools.resolve(spec.binary, source: spec.source, root: root) != nil
    }

    func isEnabled(_ support: LanguageSupport) -> Bool {
        !settings.lspDisabled.contains(support.id)
    }

    func setEnabled(_ support: LanguageSupport, _ on: Bool) {
        if on { settings.lspDisabled.remove(support.id) } else { settings.lspDisabled.insert(support.id) }
        if on { syncOpenDocuments() } else { stop(support.id) }
    }

    nonisolated private static func formatterAvailable(_ support: LanguageSupport, root: URL?) -> Bool {
        switch support.formatter {
        case .prettier: LanguageTools.resolve("prettier", source: .npm([]), root: root) != nil
        case .swiftFormat: LanguageTools.xcrunFind("swift-format") != nil
        case .clangFormat: LanguageTools.xcrunFind("clang-format") != nil
        case .python: ShellEnvironment.shared.which("ruff") != nil || ShellEnvironment.shared.which("black") != nil
        case .rustfmt: ShellEnvironment.shared.which("rustfmt") != nil
        case .server, .none: false
        }
    }

    // MARK: Install

    func install(_ support: LanguageSupport) {
        var npm: [String] = []
        var brew: [String] = []
        for source in [support.server?.source, support.formatterSource].compactMap({ $0 }) {
            switch source {
            case .npm(let p): npm += p
            case .brew(let f): brew += f
            case .path(let hint): Workspace.shared.toastMessage(hint, isError: true)
            case .xcrun: break
            }
        }
        if !brew.isEmpty {
            guard ShellEnvironment.shared.which("brew") != nil else {
                Workspace.shared.toastMessage("Homebrew isn't installed. Get it from brew.sh, then try again.", isError: true)
                return
            }
            Workspace.shared.terminals.run("brew install \(brew.joined(separator: " "))")
            Workspace.shared.toastMessage("Installing \(support.name) tools in the terminal…")
        }
        if !npm.isEmpty {
            installNPM(npm, for: support) { [weak self] ok in
                if ok { self?.syncOpenDocuments() }
            }
        }
    }

    /// npm installs share one folder, so they run one at a time.
    private var installChain: Task<Void, Never>?

    private func installNPM(_ packages: [String], for support: LanguageSupport, completion: @escaping (Bool) -> Void) {
        let unique = Array(Set(packages)).sorted()
        states[support.id] = .installing
        Workspace.shared.toastMessage("Installing \(support.name) support…")
        Workspace.shared.log("Installing language tools: \(unique.joined(separator: " "))")
        let previous = installChain
        installChain = Task {
            await previous?.value
            let r = await LanguageTools.installNPM(unique)
            await refreshInstalled()
            states[support.id] = nil
            if r.ok {
                Workspace.shared.toastMessage("\(support.name) support installed")
            } else {
                let msg = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                Workspace.shared.log("ERROR: npm install failed: \(msg)")
                states[support.id] = .failed("Install failed")
                Workspace.shared.toastMessage("Couldn't install \(support.name) support: \(msg.split(separator: "\n").first ?? "")", isError: true)
            }
            completion(r.ok)
        }
    }

    // MARK: Servers

    private func workspaceChanged(_ url: URL?) {
        stopAll()
        root = url
        diagnostics = [:]
        autoInstallAttempted = []
        Task { await refreshInstalled() }
        syncOpenDocuments()
    }

    func restartAll() {
        stopAll()
        diagnostics = [:]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.syncOpenDocuments() }
        Workspace.shared.toastMessage("Restarting language servers")
    }

    private func stopAll() {
        for id in Array(servers.keys) { stop(id) }
        open = [:]
    }

    private func stop(_ id: String) {
        guard let server = servers.removeValue(forKey: id) else { return }
        server.client.stop()
        states[id] = nil
        for (url, doc) in open where doc.supportID == id {
            open[url] = nil
            diagnostics[url] = nil
            applyDiagnostics(to: url)
        }
    }

    private func server(for support: LanguageSupport) -> Server? {
        if let s = servers[support.id] { return s }
        guard let spec = support.server, settings.lspEnabled, isEnabled(support) else { return nil }
        if case .installing = states[support.id] { return nil }
        if case .failed = states[support.id] { return nil }

        guard let exe = LanguageTools.resolve(spec.binary, source: spec.source, root: root) else {
            if case .npm(var pkgs) = spec.source, settings.lspAutoInstall, !autoInstallAttempted.contains(support.id) {
                autoInstallAttempted.insert(support.id)
                if case .npm(let formatterPkgs) = support.formatterSource { pkgs += formatterPkgs }
                installNPM(pkgs, for: support) { [weak self] ok in if ok { self?.syncOpenDocuments() } }
            } else {
                states[support.id] = .notInstalled
            }
            return nil
        }

        let workRoot = root ?? URL(fileURLWithPath: NSHomeDirectory())
        let args = spec.args.map {
            $0.replacingOccurrences(of: "{cache}", with: LanguageTools.cacheDirectory.path)
              .replacingOccurrences(of: "{project}", with: workRoot.lastPathComponent)
        }
        var env = ShellEnvironment.shared.environment
        env["PATH"] = LanguageTools.npmBin.path + ":" + (env["PATH"] ?? "")
        let client = LSPClient(name: support.name, executable: exe, arguments: args, directory: workRoot, environment: env)
        let server = Server(support: support, client: client)
        let folders: [[String: Any]] = [["uri": workRoot.absoluteString, "name": workRoot.lastPathComponent]]

        client.onNotification = { [weak self] method, params in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handleNotification(method, params, support: support) } }
        }
        client.onRequest = { method, params in
            switch method {
            case "workspace/configuration":
                let items = (params as? [String: Any])?["items"] as? [Any] ?? []
                return items.map { _ in NSNull() }
            case "workspace/workspaceFolders":
                return folders
            default:
                return nil
            }
        }
        client.onExit = { [weak self] status, stderr in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.servers[support.id] === server else { return }
                    self.servers[support.id] = nil
                    for (url, doc) in self.open where doc.supportID == support.id { self.open[url] = nil }
                    let line = stderr.split(separator: "\n").last.map(String.init) ?? ""
                    self.states[support.id] = .failed("Stopped (\(status))")
                    Workspace.shared.log("ERROR: \(support.name) language server exited with \(status). \(line)")
                }
            }
        }

        do {
            try client.start()
        } catch {
            states[support.id] = .failed("Couldn't start")
            Workspace.shared.log("ERROR: couldn't start \(support.name) server: \(error.localizedDescription)")
            return nil
        }
        servers[support.id] = server
        states[support.id] = .starting
        Workspace.shared.log("Started \(support.name) language server (\((exe as NSString).lastPathComponent))")

        let initParams: [String: Any] = [
            "processId": Int(ProcessInfo.processInfo.processIdentifier),
            "clientInfo": ["name": "LiquidCode", "version": "1.0"],
            "rootUri": workRoot.absoluteString,
            "rootPath": workRoot.path,
            "workspaceFolders": folders,
            "initializationOptions": support.initializationOptions?(root) ?? NSNull(),
            "capabilities": [
                "textDocument": [
                    "synchronization": ["didSave": true, "dynamicRegistration": false],
                    "publishDiagnostics": ["relatedInformation": false, "versionSupport": false],
                    "formatting": ["dynamicRegistration": false],
                    "hover": ["contentFormat": ["markdown", "plaintext"]],
                ],
                "workspace": ["configuration": true, "workspaceFolders": true],
                "window": ["workDoneProgress": false],
            ] as [String: Any],
        ]
        Task {
            do {
                let result = try await client.request("initialize", initParams, timeout: 60) as? [String: Any]
                server.capabilities = result?["capabilities"] as? [String: Any] ?? [:]
                client.notify("initialized", [String: Any]())
                server.ready = true
                states[support.id] = .running
                let queued = server.queued
                server.queued = []
                queued.forEach { $0() }
            } catch {
                Workspace.shared.log("ERROR: \(support.name) initialize failed: \(error.localizedDescription). \(client.recentStderr.suffix(300))")
                client.stop()
                servers[support.id] = nil
                for (url, doc) in open where doc.supportID == support.id { open[url] = nil }
                // npm tools can end up broken or mismatched: reinstall once and retry.
                if case .npm(var pkgs) = spec.source, settings.lspAutoInstall, !repairAttempted.contains(support.id) {
                    repairAttempted.insert(support.id)
                    if case .npm(let formatterPkgs) = support.formatterSource { pkgs += formatterPkgs }
                    Workspace.shared.log("Repairing \(support.name) tools…")
                    installNPM(pkgs, for: support) { [weak self] ok in if ok { self?.syncOpenDocuments() } }
                } else {
                    states[support.id] = .failed("Failed to start")
                }
            }
        }
        return server
    }

    private func whenReady(_ server: Server, _ action: @escaping () -> Void) {
        if server.ready { action() } else { server.queued.append(action) }
    }

    // MARK: Document sync

    private var openDocuments: [CodeDocument] {
        Workspace.shared.tabs.compactMap(\.document)
    }

    func syncOpenDocuments() {
        let docs = openDocuments
        let urls = Set(docs.map(\.url))
        for url in open.keys where !urls.contains(url) { didClose(url) }
        for doc in docs where open[doc.url] == nil { didOpen(doc) }
    }

    private func didOpen(_ doc: CodeDocument) {
        guard let support = LanguageSupport.forLanguage(doc.language.id), let server = server(for: support) else { return }
        open[doc.url] = OpenDocument(supportID: support.id, version: 1)
        whenReady(server) {
            server.client.notify("textDocument/didOpen", ["textDocument": [
                "uri": doc.url.absoluteString,
                "languageId": support.languageID(doc.url),
                "version": 1,
                "text": doc.text,
            ]])
        }
    }

    private func didClose(_ url: URL) {
        guard let doc = open.removeValue(forKey: url) else { return }
        changeWork[url]?.cancel()
        diagnostics[url] = nil
        guard let server = servers[doc.supportID] else { return }
        whenReady(server) { server.client.notify("textDocument/didClose", ["textDocument": ["uri": url.absoluteString]]) }
    }

    /// Debounced full-document sync after edits.
    func documentChanged(_ doc: CodeDocument) {
        guard open[doc.url] != nil else { return }
        changeWork[doc.url]?.cancel()
        let work = DispatchWorkItem { [weak self, weak doc] in
            guard let self, let doc else { return }
            self.flushChange(doc)
        }
        changeWork[doc.url] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func flushChange(_ doc: CodeDocument) {
        changeWork[doc.url]?.cancel()
        changeWork[doc.url] = nil
        guard var entry = open[doc.url], let server = servers[entry.supportID] else { return }
        entry.version += 1
        open[doc.url] = entry
        let version = entry.version
        let text = doc.text
        whenReady(server) {
            server.client.notify("textDocument/didChange", [
                "textDocument": ["uri": doc.url.absoluteString, "version": version],
                "contentChanges": [["text": text]],
            ])
        }
    }

    func documentSaved(_ doc: CodeDocument) {
        guard let entry = open[doc.url], let server = servers[entry.supportID] else { return }
        flushChange(doc)
        whenReady(server) {
            server.client.notify("textDocument/didSave", ["textDocument": ["uri": doc.url.absoluteString], "text": doc.text])
        }
    }

    /// Re-open a document whose language was changed by the user.
    func languageChanged(_ doc: CodeDocument) {
        didClose(doc.url)
        applyDiagnostics(to: doc.url)
        didOpen(doc)
    }

    // MARK: Diagnostics

    private func handleNotification(_ method: String, _ params: Any?, support: LanguageSupport) {
        guard let p = params as? [String: Any] else { return }
        switch method {
        case "textDocument/publishDiagnostics":
            guard let uri = p["uri"] as? String, let url = URL(string: uri)?.standardizedFileURL else { return }
            let list = (p["diagnostics"] as? [[String: Any]] ?? []).compactMap { Self.parseDiagnostic($0, url: url) }
                .sorted { ($0.line, $0.character) < ($1.line, $1.character) }
            diagnostics[url] = list.isEmpty ? nil : list
            applyDiagnostics(to: url)
        case "window/showMessage":
            if let type = p["type"] as? Int, type == 1, let msg = p["message"] as? String {
                Workspace.shared.toastMessage("\(support.name): \(msg)", isError: true)
            }
        case "window/logMessage":
            if let type = p["type"] as? Int, type == 1, let msg = p["message"] as? String {
                Workspace.shared.log("\(support.name): \(msg)")
            }
        default:
            break
        }
    }

    private static func parseDiagnostic(_ d: [String: Any], url: URL) -> Diagnostic? {
        guard let range = d["range"] as? [String: Any],
              let start = range["start"] as? [String: Any], let end = range["end"] as? [String: Any],
              let message = d["message"] as? String else { return nil }
        let code: String? = (d["code"] as? String) ?? (d["code"] as? NSNumber).map { $0.stringValue }
        return Diagnostic(url: url,
                          line: start["line"] as? Int ?? 0, character: start["character"] as? Int ?? 0,
                          endLine: end["line"] as? Int ?? 0, endCharacter: end["character"] as? Int ?? 0,
                          severity: d["severity"] as? Int ?? 1, message: message,
                          source: d["source"] as? String, code: code)
    }

    func diagnostics(for url: URL) -> [Diagnostic] { diagnostics[url] ?? [] }

    func applyDiagnostics(to url: URL) {
        guard let doc = openDocuments.first(where: { $0.url == url }) else { return }
        EditorHostCache.existingHost(for: doc)?.textView.setDiagnostics(diagnostics[url] ?? [])
    }

    // MARK: Formatting

    func canFormat(_ doc: CodeDocument) -> Bool {
        LanguageSupport.forLanguage(doc.language.id)?.formatter != nil
    }

    /// Formats a document in place (undoable). Returns true if the text changed.
    @discardableResult
    func format(_ doc: CodeDocument, quiet: Bool = false) async -> Bool {
        guard let support = LanguageSupport.forLanguage(doc.language.id), let kind = support.formatter else {
            if !quiet { Workspace.shared.toastMessage("No formatter for \(doc.language.name)", isError: true) }
            return false
        }
        formatting.insert(doc.url)
        defer { formatting.remove(doc.url) }
        let original = doc.text
        var formatted: String?
        var failure: String?

        switch kind {
        case .prettier(let plugins):
            (formatted, failure) = await runPrettier(doc, plugins: plugins, support: support)
        case .swiftFormat:
            if let exe = LanguageTools.xcrunFind("swift-format") {
                var args = ["format", "--assume-filename", doc.url.path]
                if let config = swiftFormatConfig(for: doc.url) { args += ["--configuration", config] }
                (formatted, failure) = await runFormatter(exe, args, doc)
            } else { failure = "swift-format wasn't found (it ships with Xcode 16+)" }
        case .clangFormat:
            if let exe = LanguageTools.xcrunFind("clang-format") {
                (formatted, failure) = await runFormatter(exe, ["--assume-filename=\(doc.url.path)"], doc)
            } else { failure = "clang-format wasn't found" }
        case .python:
            if let ruff = ShellEnvironment.shared.which("ruff") {
                (formatted, failure) = await runFormatter(ruff, ["format", "--stdin-filename", doc.url.path, "-"], doc)
            } else if let black = ShellEnvironment.shared.which("black") {
                (formatted, failure) = await runFormatter(black, ["-q", "--stdin-filename", doc.url.path, "-"], doc)
            } else {
                failure = "Install ruff to format Python (Settings → Languages → Python → Install)"
            }
        case .rustfmt:
            if let exe = ShellEnvironment.shared.which("rustfmt") {
                (formatted, failure) = await runFormatter(exe, ["--edition", "2021", "--emit", "stdout"], doc)
            } else {
                (formatted, failure) = await formatWithServer(doc, support: support)
            }
        case .server:
            (formatted, failure) = await formatWithServer(doc, support: support)
        }

        if let failure {
            if !quiet { Workspace.shared.toastMessage("Format failed: \(failure)", isError: true) }
            Workspace.shared.log("ERROR: format \(doc.url.lastPathComponent): \(failure)")
            return false
        }
        guard let formatted, formatted != original, doc.text == original else { return false }
        if let tv = doc.textView {
            tv.applyExternalEdit(formatted)
        } else {
            doc.textDidChange(formatted)
        }
        return true
    }

    private func runFormatter(_ exe: String, _ args: [String], _ doc: CodeDocument) async -> (String?, String?) {
        let cwd = root ?? doc.url.deletingLastPathComponent()
        let r = await ProcessRunner.run(exe, args, cwd: cwd, input: doc.text)
        if r.ok && !r.stdout.isEmpty { return (r.stdout, nil) }
        let msg = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return (nil, msg.isEmpty ? "\((exe as NSString).lastPathComponent) exited with \(r.status)" : String(msg.prefix(300)))
    }

    private func runPrettier(_ doc: CodeDocument, plugins: [String], support: LanguageSupport) async -> (String?, String?) {
        var exe = LanguageTools.resolve("prettier", source: .npm([]), root: root)
        let missingPlugin = plugins.contains { LanguageTools.npmPackageEntry($0, root: root) == nil }
        if exe == nil || missingPlugin {
            guard settings.lspAutoInstall else { return (nil, "Prettier isn't installed (Settings → Languages)") }
            let ok = await withCheckedContinuation { c in
                installNPM(LanguageSupport.prettierPackages, for: support) { c.resume(returning: $0) }
            }
            guard ok else { return (nil, "Couldn't install Prettier") }
            exe = LanguageTools.resolve("prettier", source: .npm([]), root: root)
        }
        guard let exe else { return (nil, "Prettier isn't installed") }
        var args = ["--stdin-filepath", doc.url.path]
        for plugin in plugins {
            if let entry = LanguageTools.npmPackageEntry(plugin, root: root) { args += ["--plugin", entry] }
        }
        return await runFormatter(exe, args, doc)
    }

    private func formatWithServer(_ doc: CodeDocument, support: LanguageSupport) async -> (String?, String?) {
        guard let entry = open[doc.url], let server = servers[entry.supportID], server.ready else {
            return (nil, "The \(support.name) language server isn't running")
        }
        guard server.capabilities["documentFormattingProvider"] != nil else {
            return (nil, "The \(support.name) language server can't format documents")
        }
        flushChange(doc)
        do {
            let result = try await server.client.request("textDocument/formatting", [
                "textDocument": ["uri": doc.url.absoluteString],
                "options": ["tabSize": settings.tabSize, "insertSpaces": settings.insertSpaces],
            ], timeout: 20)
            guard let edits = result as? [[String: Any]] else { return (doc.text, nil) }
            return (Self.apply(edits, to: doc.text), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    /// Applies LSP TextEdits (UTF-16 line/character positions).
    static func apply(_ edits: [[String: Any]], to text: String) -> String {
        let ns = NSMutableString(string: text)
        let starts = lineStarts(text as NSString)
        func offset(_ pos: [String: Any]?) -> Int {
            let line = pos?["line"] as? Int ?? 0
            let ch = pos?["character"] as? Int ?? 0
            guard line < starts.count else { return ns.length }
            return min(starts[line] + ch, ns.length)
        }
        let resolved = edits.compactMap { e -> (NSRange, String)? in
            guard let r = e["range"] as? [String: Any] else { return nil }
            let a = offset(r["start"] as? [String: Any]), b = offset(r["end"] as? [String: Any])
            return (NSRange(location: a, length: max(0, b - a)), e["newText"] as? String ?? "")
        }.sorted { $0.0.location > $1.0.location }
        for (range, newText) in resolved { ns.replaceCharacters(in: range, with: newText) }
        return ns as String
    }

    static func lineStarts(_ s: NSString) -> [Int] {
        var starts = [0]
        for i in 0..<s.length where s.character(at: i) == 10 { starts.append(i + 1) }
        return starts
    }

    /// Uses the project's .swift-format if present; otherwise one matching the editor's indent settings.
    private func swiftFormatConfig(for url: URL) -> String? {
        var dir = url.deletingLastPathComponent()
        while dir.path != "/" {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".swift-format").path) { return nil }
            if let root, dir.path == root.path { break }
            dir.deleteLastPathComponent()
        }
        let indent: [String: Any] = settings.insertSpaces ? ["spaces": settings.tabSize] : ["tabs": 1]
        let config: [String: Any] = ["version": 1, "indentation": indent, "lineLength": 120, "tabWidth": settings.tabSize]
        let file = LanguageTools.cacheDirectory.appendingPathComponent("swift-format-\(settings.insertSpaces ? "s" : "t")\(settings.tabSize).json")
        if let data = try? JSONSerialization.data(withJSONObject: config) { try? data.write(to: file) }
        return file.path
    }
}
