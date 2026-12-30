import SwiftUI
import AppKit

@MainActor
final class ClaudeChat: ObservableObject {
    static let shared = ClaudeChat()

    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isRunning = false
    @Published var draft = ""
    @Published var includeEditorContext = true
    @Published var pendingApproval: ApprovalRequest?
    @Published private(set) var cliPath: String?
    @Published private(set) var cliVersion: String?
    @Published private(set) var auth: ClaudeCodeAuth = .unknown
    @Published private(set) var isDetecting = false
    private var authPoll: Timer?
    @Published private(set) var hasAPIKey = SecureStore.get(SecureStore.anthropicKey) != nil
    @Published private(set) var lastCost: Double = 0

    private var root: URL?
    private var sessionID: String?
    private var apiConversation: [[String: Any]] = []
    private var runTask: Task<Void, Never>?
    private var process: Process?
    private var alwaysAllow: Set<String> = []

    private init() {
        detectCLI()
    }

    var settings: AppSettings { .shared }

    var isReady: Bool {
        switch settings.claudeBackend {
        // Older CLIs without `auth status` report .unknown; let those through.
        case .claudeCode: cliPath != nil && auth != .signedOut
        case .api: hasAPIKey
        }
    }

    /// Finds the Claude Code CLI, then checks its version and sign-in state.
    func detectCLI(announce: Bool = false) {
        let custom = (settings.claudeCLIPath.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        isDetecting = true
        Task {
            let found: String? = await Task.detached(priority: .userInitiated) {
                let candidates = [custom, NSHomeDirectory() + "/.local/bin/claude", NSHomeDirectory() + "/.claude/local/claude"].filter { !$0.isEmpty }
                return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? ShellEnvironment.shared.which("claude")
            }.value
            cliPath = found
            guard let found else {
                cliVersion = nil
                auth = .unknown
                isDetecting = false
                if announce { Workspace.shared.toastMessage("Claude Code CLI not found", isError: true) }
                return
            }
            async let version = ProcessRunner.run(found, ["--version"], cwd: nil)
            async let status = ProcessRunner.run(found, ["auth", "status", "--json"], cwd: nil)
            let (v, st) = await (version, status)
            cliVersion = v.stdout.split(separator: " ").first.map(String.init)
            auth = ClaudeCodeAuth.parse(st)
            isDetecting = false
            if case .signedIn = auth { stopAuthPolling() }
            if announce {
                switch auth {
                case .signedIn(let email, _): Workspace.shared.toastMessage("Claude Code is signed in\(email.map { " as \($0)" } ?? "")")
                case .signedOut: Workspace.shared.toastMessage("Found Claude Code, but you're not signed in", isError: true)
                case .unknown: Workspace.shared.toastMessage("Found Claude Code \(cliVersion ?? "")")
                }
            }
        }
    }

    private func stopAuthPolling() {
        authPoll?.invalidate()
        authPoll = nil
    }

    func setAPIKey(_ key: String) {
        SecureStore.set(key.trimmingCharacters(in: .whitespacesAndNewlines), for: SecureStore.anthropicKey)
        hasAPIKey = SecureStore.get(SecureStore.anthropicKey) != nil
    }

    func workspaceChanged(_ url: URL?) {
        guard url != root else { return }
        root = url
        newChat()
    }

    func newChat() {
        stop()
        messages = []
        sessionID = nil
        apiConversation = []
        alwaysAllow = []
        lastCost = 0
    }

    func stop() {
        runTask?.cancel()
        runTask = nil
        if let p = process, p.isRunning { p.interrupt(); p.terminate() }
        process = nil
        pendingApproval?.respond(.deny)
        pendingApproval = nil
        if isRunning {
            messages.last?.isStreaming = false
            isRunning = false
        }
    }

    // MARK: Sending

    func send(_ raw: String? = nil) {
        let text = (raw ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isRunning else { return }
        if raw == nil { draft = "" }
        let (context, label) = includeEditorContext ? editorContext() : (nil, nil)
        messages.append(ChatMessage(role: .user, text: text, contextLabel: label))
        let prompt = context.map { "\($0)\n\n\(text)" } ?? text
        let reply = ChatMessage(role: .assistant)
        reply.isStreaming = true
        messages.append(reply)
        isRunning = true
        switch settings.claudeBackend {
        case .claudeCode: runClaudeCode(prompt: prompt, into: reply)
        case .api:
            runTask = Task { [weak self] in
                await self?.runAPI(prompt: prompt, into: reply)
            }
        }
    }

    func askAboutSelection() {
        guard let doc = Workspace.shared.activeDocument else { return }
        withAnimation(.smooth) { Workspace.shared.showClaudePanel = true }
        if doc.selectedText.isEmpty {
            draft = "Explain what \(Workspace.shared.relativePath(doc.url)) does."
        } else {
            draft = "Explain the selected code."
        }
    }

    private func editorContext() -> (String?, String?) {
        guard let doc = Workspace.shared.activeDocument else { return (nil, nil) }
        let path = Workspace.shared.relativePath(doc.url)
        var lines = ["<editor_context>", "The user is viewing \(path) (\(doc.language.name)), cursor at line \(doc.cursorLine)."]
        let selection = doc.selectedText
        var label = path
        if !selection.isEmpty {
            let startLine = doc.cursorLine
            lines.append("Selected text:")
            lines.append("```\(doc.language.id)\n\(selection.prefix(20_000))\n```")
            label += " (selection, line \(startLine))"
        }
        lines.append("</editor_context>")
        return (lines.joined(separator: "\n"), label)
    }

    private func finish(_ reply: ChatMessage) {
        reply.isStreaming = false
        isRunning = false
        process = nil
        runTask = nil
        if reply.blocks.isEmpty { reply.append(.notice, "No response.") }
        Workspace.shared.refreshTree()
        for tab in Workspace.shared.tabs { tab.document?.reloadIfChangedOnDisk() }
    }

    // MARK: - Claude Code CLI backend

    private func runClaudeCode(prompt: String, into reply: ChatMessage) {
        guard let cli = cliPath else {
            reply.append(.error, "Claude Code CLI not found. Install it or switch to the Claude API backend.")
            finish(reply)
            return
        }
        var args = ["-p", prompt, "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                    "--model", settings.claudeModel,
                    "--permission-mode", settings.claudePermissionMode,
                    "--append-system-prompt", "You are running inside LiquidCode, a macOS code editor. The user sees your file edits live in their editor tabs."]
        if let sessionID { args += ["--resume", sessionID] }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: cli)
        p.arguments = args
        p.currentDirectoryURL = root ?? URL(fileURLWithPath: NSHomeDirectory())
        var env = ShellEnvironment.shared.environment
        env["CLAUDE_CODE_ENTRYPOINT"] = "sdk-liquidcode"
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice

        let parser = StreamJSONParser(chat: self, reply: reply)
        let buffer = LineBuffer()
        out.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            let lines = buffer.append(chunk)
            guard !lines.isEmpty else { return }
            let objects = lines.compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async { MainActor.assumeIsolated { objects.forEach(parser.handle) } }
        }
        let errBuffer = LineBuffer()
        err.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty { _ = errBuffer.append(chunk, splitLines: false) }
        }
        p.terminationHandler = { proc in
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            let status = proc.terminationStatus
            let reason = proc.terminationReason
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard reply.isStreaming else { return }
                    if status != 0 && reason == .exit && !parser.sawResult {
                        let msg = errBuffer.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        reply.append(.error, msg.isEmpty ? "Claude Code exited with status \(status)." : msg)
                        if msg.localizedCaseInsensitiveContains("login") || msg.localizedCaseInsensitiveContains("api key") || msg.localizedCaseInsensitiveContains("auth") {
                            reply.append(.notice, "Sign in by running `claude` once in the terminal (Claude panel → Sign In).")
                        }
                    }
                    self.finish(reply)
                }
            }
        }
        do {
            try p.run()
            process = p
        } catch {
            reply.append(.error, "Couldn't start Claude Code: \(error.localizedDescription)")
            finish(reply)
        }
    }

    fileprivate func updateSession(_ id: String?) {
        if let id { sessionID = id }
    }

    fileprivate func addCost(_ cost: Double) { lastCost += cost }

    /// Parses `claude -p --output-format stream-json` events.
    @MainActor
    final class StreamJSONParser {
        weak var chat: ClaudeChat?
        let reply: ChatMessage
        var sawResult = false
        private var liveText: [Int: ChatBlock] = [:]
        private var liveThinking: [Int: ChatBlock] = [:]
        private var unconfirmedText: [ChatBlock] = []
        private var unconfirmedThinking: [ChatBlock] = []
        private var tools: [String: ToolActivity] = [:]
        private var producedText = false

        init(chat: ClaudeChat, reply: ChatMessage) {
            self.chat = chat
            self.reply = reply
        }

        func handle(_ obj: [String: Any]) {
            switch obj["type"] as? String {
            case "system":
                if obj["subtype"] as? String == "init" { chat?.updateSession(obj["session_id"] as? String) }
            case "stream_event":
                guard let event = obj["event"] as? [String: Any] else { return }
                handleStreamEvent(event)
            case "assistant":
                chat?.updateSession(obj["session_id"] as? String)
                let content = ((obj["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? []
                for block in content { handleAssistantBlock(block) }
            case "user":
                let content = ((obj["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? []
                for block in content where block["type"] as? String == "tool_result" {
                    guard let id = block["tool_use_id"] as? String, let tool = tools[id] else { continue }
                    tool.result = ClaudeChat.flattenToolResult(block["content"])
                    tool.status = (block["is_error"] as? Bool) == true ? .failed : .done
                }
            case "result":
                sawResult = true
                chat?.updateSession(obj["session_id"] as? String)
                if let cost = obj["total_cost_usd"] as? Double { chat?.addCost(cost) }
                if (obj["is_error"] as? Bool) == true {
                    let detail = (obj["result"] as? String) ?? (obj["subtype"] as? String) ?? "Unknown error"
                    reply.append(.error, detail)
                } else if !producedText, let result = obj["result"] as? String, !result.isEmpty {
                    reply.append(.text, result)
                }
                for tool in tools.values where tool.status == .running { tool.status = .done }
                var footer: [String] = []
                if let ms = obj["duration_ms"] as? Double { footer.append(String(format: "%.1fs", ms / 1000)) }
                if let turns = obj["num_turns"] as? Int { footer.append("\(turns) turn\(turns == 1 ? "" : "s")") }
                if let cost = obj["total_cost_usd"] as? Double, cost > 0 { footer.append(String(format: "$%.4f", cost)) }
                if !footer.isEmpty { reply.append(.notice, footer.joined(separator: " · ")) }
                if let chat { chat.finish(reply) }
            default:
                break
            }
        }

        private func handleStreamEvent(_ event: [String: Any]) {
            let index = event["index"] as? Int ?? 0
            switch event["type"] as? String {
            case "message_start":
                liveText = [:]
                liveThinking = [:]
            case "content_block_start":
                let block = event["content_block"] as? [String: Any] ?? [:]
                switch block["type"] as? String {
                case "text":
                    let b = reply.append(.text)
                    liveText[index] = b
                    unconfirmedText.append(b)
                    producedText = true
                case "thinking":
                    let b = reply.append(.thinking)
                    liveThinking[index] = b
                    unconfirmedThinking.append(b)
                default: break
                }
            case "content_block_delta":
                let delta = event["delta"] as? [String: Any] ?? [:]
                switch delta["type"] as? String {
                case "text_delta": liveText[index]?.text += delta["text"] as? String ?? ""
                case "thinking_delta": liveThinking[index]?.text += delta["thinking"] as? String ?? ""
                default: break
                }
            default:
                break
            }
        }

        private func handleAssistantBlock(_ block: [String: Any]) {
            switch block["type"] as? String {
            case "text":
                let text = block["text"] as? String ?? ""
                producedText = true
                if !unconfirmedText.isEmpty {
                    unconfirmedText.removeFirst().text = text
                } else if !text.isEmpty {
                    reply.append(.text, text)
                }
            case "thinking":
                let text = block["thinking"] as? String ?? ""
                if !unconfirmedThinking.isEmpty {
                    let b = unconfirmedThinking.removeFirst()
                    if !text.isEmpty { b.text = text }
                } else if !text.isEmpty {
                    reply.append(.thinking, text)
                }
            case "tool_use":
                guard let id = block["id"] as? String, tools[id] == nil else { return }
                let name = block["name"] as? String ?? "tool"
                let input = block["input"] as? [String: Any] ?? [:]
                let activity = ToolActivity(id: id, name: name, summary: ClaudeChat.cliToolSummary(name: name, input: input),
                                            detail: ClaudeChat.prettyJSON(input))
                tools[id] = activity
                reply.append(.tool(activity))
            default:
                break
            }
        }
    }

    static func cliToolSummary(name: String, input: [String: Any]) -> String {
        func rel(_ p: String?) -> String {
            guard let p else { return "" }
            return Workspace.shared.relativePath(URL(fileURLWithPath: p))
        }
        switch name {
        case "Read": return "Read \(rel(input["file_path"] as? String))"
        case "Write": return "Write \(rel(input["file_path"] as? String))"
        case "Edit", "MultiEdit": return "Edit \(rel(input["file_path"] as? String))"
        case "Bash": return "Run `\((input["command"] as? String ?? "").prefix(80))`"
        case "Grep": return "Search “\(input["pattern"] as? String ?? "")”"
        case "Glob": return "Find \(input["pattern"] as? String ?? "")"
        case "LS": return "List \(rel(input["path"] as? String))"
        case "WebFetch": return "Fetch \(input["url"] as? String ?? "")"
        case "WebSearch": return "Search the web for “\(input["query"] as? String ?? "")”"
        case "TodoWrite": return "Update plan"
        case "Task", "Agent": return "Delegate: \(input["description"] as? String ?? "subtask")"
        default: return name
        }
    }

    static func flattenToolResult(_ content: Any?) -> String {
        if let s = content as? String { return s }
        if let arr = content as? [[String: Any]] {
            return arr.compactMap { $0["text"] as? String }.joined(separator: "\n")
        }
        return ""
    }

    static func prettyJSON(_ obj: Any) -> String {
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "\(obj)" }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Claude API backend

    private var systemPrompt: String {
        """
        You are Claude, an AI coding assistant built into LiquidCode, a code editor for macOS. \
        The user's project is at \(root?.path ?? "(no folder open)"). Use the provided tools to explore and modify the project; \
        paths are relative to the project root. Read files before editing them, and prefer edit_file for targeted changes. \
        The user sees your file edits live in their editor. Keep explanations concise and use Markdown.
        """
    }

    private func runAPI(prompt: String, into reply: ChatMessage) async {
        defer { finish(reply) }
        guard let key = SecureStore.get(SecureStore.anthropicKey) else {
            reply.append(.error, "Add your Anthropic API key in the Claude panel settings.")
            return
        }
        guard let root else {
            reply.append(.error, "Open a folder first so Claude can work with your files.")
            return
        }
        apiConversation.append(["role": "user", "content": [["type": "text", "text": prompt]]])
        let tools = ClaudeTools(root: root)

        for _ in 0..<40 {
            if Task.isCancelled { return }
            let turn: APITurn
            do {
                turn = try await streamTurn(key: key, into: reply)
            } catch is CancellationError {
                return
            } catch {
                reply.append(.error, error.localizedDescription)
                // Roll back the dangling user turn so the conversation stays valid.
                if apiConversation.last?["role"] as? String == "user" { apiConversation.removeLast() }
                return
            }
            apiConversation.append(["role": "assistant", "content": turn.content])

            switch turn.stopReason {
            case "refusal":
                reply.append(.notice, "Claude declined this request.")
                return
            case "max_tokens":
                if !turn.toolUses.isEmpty { reply.append(.notice, "Response hit the output limit before a tool call finished.") }
                else { reply.append(.notice, "Response hit the output limit.") }
                return
            case "pause_turn":
                continue
            case "tool_use":
                break
            default:
                return
            }

            var results: [[String: Any]] = []
            for use in turn.toolUses {
                if Task.isCancelled { return }
                results.append(await runTool(use, tools: tools))
            }
            apiConversation.append(["role": "user", "content": results])
        }
        reply.append(.notice, "Stopped after 40 tool rounds.")
    }

    private struct ToolUse {
        let id: String
        let name: String
        let input: [String: Any]?
        let rawInput: String
        let activity: ToolActivity
    }

    private struct APITurn {
        var content: [[String: Any]]
        var stopReason: String?
        var toolUses: [ToolUse]
    }

    private struct APIError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func requestBody() -> [String: Any] {
        let model = settings.claudeModel
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 64000,
            "stream": true,
            "system": systemPrompt,
            "tools": ClaudeTools.definitions,
            "messages": apiConversation,
            "thinking": ["type": "adaptive", "display": "summarized"],
            "output_config": ["effort": settings.claudeEffort],
        ]
        if model != "claude-haiku-5-5" {
            body["fallbacks"] = "default"
        }
        return body
    }

    private func streamTurn(key: String, into reply: ChatMessage) async throws -> APITurn {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if settings.claudeModel != "claude-haiku-5-5" {
            req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: requestBody())

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data()
            for try await b in bytes { data.append(b) }
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let msg = (obj?["error"] as? [String: Any])?["message"] as? String ?? String(decoding: data.prefix(500), as: UTF8.self)
            throw APIError(message: "API error \(status): \(msg)")
        }

        var blocks: [Int: [String: Any]] = [:]
        var partialJSON: [Int: String] = [:]
        var uiText: [Int: ChatBlock] = [:]
        var uiThinking: [Int: ChatBlock] = [:]
        var activities: [Int: ToolActivity] = [:]
        var order: [Int] = []
        var stopReason: String?
        func appendField(_ i: Int, _ key: String, _ value: String) {
            guard var b = blocks[i] else { return }
            b[key] = (b[key] as? String ?? "") + value
            blocks[i] = b
        }

        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let data = payload.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let index = event["index"] as? Int ?? 0
            switch event["type"] as? String {
            case "content_block_start":
                guard let block = event["content_block"] as? [String: Any] else { continue }
                blocks[index] = block
                order.append(index)
                switch block["type"] as? String {
                case "text": uiText[index] = reply.append(.text, block["text"] as? String ?? "")
                case "thinking": uiThinking[index] = reply.append(.thinking)
                case "tool_use":
                    let name = block["name"] as? String ?? "tool"
                    let a = ToolActivity(id: block["id"] as? String ?? UUID().uuidString, name: name, summary: name, detail: "")
                    activities[index] = a
                    reply.append(.tool(a))
                    partialJSON[index] = ""
                case "fallback":
                    let from = (block["from"] as? [String: Any])?["model"] as? String ?? "model"
                    let to = (block["to"] as? [String: Any])?["model"] as? String ?? "fallback"
                    reply.append(.notice, "\(ClaudeModelOption.label(for: from)) declined; continuing with \(ClaudeModelOption.label(for: to)).")
                default: break
                }
            case "content_block_delta":
                guard let delta = event["delta"] as? [String: Any] else { continue }
                switch delta["type"] as? String {
                case "text_delta":
                    let t = delta["text"] as? String ?? ""
                    appendField(index, "text", t)
                    uiText[index]?.text += t
                case "thinking_delta":
                    let t = delta["thinking"] as? String ?? ""
                    appendField(index, "thinking", t)
                    uiThinking[index]?.text += t
                case "signature_delta":
                    appendField(index, "signature", delta["signature"] as? String ?? "")
                case "input_json_delta":
                    partialJSON[index, default: ""] += delta["partial_json"] as? String ?? ""
                    activities[index]?.detail = partialJSON[index] ?? ""
                case "citations_delta":
                    if let c = delta["citation"] {
                        var list = blocks[index]?["citations"] as? [Any] ?? []
                        list.append(c)
                        blocks[index]?["citations"] = list
                    }
                default: break
                }
            case "content_block_stop":
                if blocks[index]?["type"] as? String == "tool_use" {
                    let raw = partialJSON[index] ?? ""
                    let parsed = raw.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
                    blocks[index]?["input"] = parsed ?? [:]
                    if let a = activities[index] {
                        a.summary = ClaudeTools.summary(name: a.name, input: parsed ?? [:])
                        a.detail = parsed.map(ClaudeChat.prettyJSON) ?? raw
                    }
                }
            case "message_delta":
                if let d = event["delta"] as? [String: Any], let r = d["stop_reason"] as? String { stopReason = r }
            case "error":
                let msg = (event["error"] as? [String: Any])?["message"] as? String ?? "Stream error"
                throw APIError(message: msg)
            default:
                break
            }
        }

        let content = order.compactMap { blocks[$0] }
        let uses: [ToolUse] = order.compactMap { i in
            guard let b = blocks[i], b["type"] as? String == "tool_use", let a = activities[i] else { return nil }
            let raw = partialJSON[i] ?? ""
            let parsed = raw.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
            return ToolUse(id: b["id"] as? String ?? "", name: b["name"] as? String ?? "", input: parsed, rawInput: raw, activity: a)
        }
        return APITurn(content: content, stopReason: stopReason, toolUses: uses)
    }

    private func runTool(_ use: ToolUse, tools: ClaudeTools) async -> [String: Any] {
        func result(_ text: String, error: Bool) -> [String: Any] {
            use.activity.result = text
            use.activity.status = error ? .failed : .done
            var r: [String: Any] = ["type": "tool_result", "tool_use_id": use.id, "content": text]
            if error { r["is_error"] = true }
            return r
        }
        guard let input = use.input else {
            return result("INVALID_JSON: the tool input could not be parsed. Raw input: \(use.rawInput.prefix(2000))", error: true)
        }
        if let problem = ClaudeTools.validate(name: use.name, input: input) {
            return result("Invalid input: \(problem)", error: true)
        }
        if let category = ClaudeTools.needsApproval(use.name) {
            let autoEdit = category == "edit" && settings.claudeAutoApproveEdits
            if !autoEdit && !alwaysAllow.contains(category) {
                use.activity.status = .awaitingApproval
                let decision = await requestApproval(title: use.activity.summary, detail: approvalDetail(use.name, input), category: category)
                switch decision {
                case .deny:
                    use.activity.status = .denied
                    return result("The user denied this action.", error: true)
                case .allowAlways:
                    alwaysAllow.insert(category)
                case .allow:
                    break
                }
                use.activity.status = .running
            }
        }
        do {
            let out = try await tools.execute(name: use.name, input: input)
            return result(out, error: false)
        } catch {
            return result(error.localizedDescription, error: true)
        }
    }

    private func approvalDetail(_ name: String, _ input: [String: Any]) -> String {
        switch name {
        case "write_file": return String((input["content"] as? String ?? "").prefix(3000))
        case "edit_file": return "- " + (input["old_string"] as? String ?? "").replacingOccurrences(of: "\n", with: "\n- ") +
            "\n+ " + (input["new_string"] as? String ?? "").replacingOccurrences(of: "\n", with: "\n+ ")
        case "run_command": return input["command"] as? String ?? ""
        default: return ClaudeChat.prettyJSON(input)
        }
    }

    private func requestApproval(title: String, detail: String, category: String) async -> ApprovalDecision {
        await withCheckedContinuation { continuation in
            var resumed = false
            pendingApproval = ApprovalRequest(title: title, detail: detail, category: category) { [weak self] decision in
                guard !resumed else { return }
                resumed = true
                self?.pendingApproval = nil
                continuation.resume(returning: decision)
            }
        }
    }

    /// Runs `claude auth login` in the terminal, then watches for sign-in to finish.
    func signInWithClaudeCode() {
        guard let cli = cliPath else { return }
        Workspace.shared.terminals.run("'\(cli)' auth login")
        stopAuthPolling()
        var remaining = 60
        authPoll = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated {
                let chat = ClaudeChat.shared
                remaining -= 1
                if remaining <= 0 { chat.stopAuthPolling(); return }
                if case .signedIn = chat.auth { return }
                chat.detectCLI()
            }
        }
    }

    func signOutOfClaudeCode() {
        guard let cli = cliPath else { return }
        Task {
            let r = await ProcessRunner.run(cli, ["auth", "logout"], cwd: nil)
            if !r.ok { Workspace.shared.toastMessage("Sign out failed: \(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))", isError: true) }
            detectCLI()
        }
    }

    func installClaudeCode() {
        Workspace.shared.terminals.run("curl -fsSL https://claude.ai/install.sh | bash")
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.detectCLI() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { self.detectCLI() }
    }
}

/// Thread-safe accumulator for process output.
final class LineBuffer: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()

    /// Appends a chunk and returns any complete lines (when splitting).
    func append(_ chunk: Data, splitLines: Bool = true) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
        guard splitLines else { return [] }
        var lines: [Data] = []
        while let nl = data.firstIndex(of: 10) {
            lines.append(Data(data[data.startIndex..<nl]))
            data.removeSubrange(data.startIndex...nl)
        }
        return lines
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Sign-in state reported by `claude auth status --json`.
enum ClaudeCodeAuth: Equatable {
    case unknown
    case signedOut
    case signedIn(email: String?, plan: String?)

    static func parse(_ result: ProcessResult) -> ClaudeCodeAuth {
        guard let data = result.stdout.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let loggedIn = obj["loggedIn"] as? Bool else { return .unknown }
        guard loggedIn else { return .signedOut }
        let plan = (obj["subscriptionType"] as? String).map { $0.prefix(1).uppercased() + $0.dropFirst() }
            ?? (obj["authMethod"] as? String == "claude.ai" ? nil : obj["authMethod"] as? String)
        return .signedIn(email: obj["email"] as? String, plan: plan)
    }

    var summary: String {
        switch self {
        case .unknown: "Sign-in status unknown"
        case .signedOut: "Not signed in"
        case .signedIn(let email, let plan):
            "Signed in" + (email.map { " as \($0)" } ?? "") + (plan.map { " · \($0)" } ?? "")
        }
    }
}
