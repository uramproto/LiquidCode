import Foundation

/// Client-side tools exposed to Claude in API mode. All paths are confined to the workspace root.
@MainActor
struct ClaudeTools {
    let root: URL

    static var definitions: [[String: Any]] {
        func tool(_ name: String, _ description: String, _ properties: [String: Any], required: [String]) -> [String: Any] {
            [
                "name": name,
                "description": description,
                "eager_input_streaming": true,
                "input_schema": ["type": "object", "properties": properties, "required": required, "additionalProperties": false] as [String: Any],
            ]
        }
        let str: (String) -> [String: Any] = { ["type": "string", "description": $0] }
        let int: (String) -> [String: Any] = { ["type": "integer", "description": $0] }
        return [
            tool("list_directory", "List files and folders at a path relative to the project root. Use \".\" for the root.",
                 ["path": str("Directory path relative to the project root")], required: ["path"]),
            tool("read_file", "Read a text file. Returns lines prefixed with line numbers. Use start_line/end_line for large files.",
                 ["path": str("File path relative to the project root"), "start_line": int("First line (1-based), optional"), "end_line": int("Last line (inclusive), optional")],
                 required: ["path"]),
            tool("search_files", "Search file contents in the project with a regular expression. Returns file:line: text matches.",
                 ["pattern": str("Regular expression (case-insensitive)"), "glob": str("Optional filename glob such as *.swift")],
                 required: ["pattern"]),
            tool("write_file", "Create or overwrite a file with the full given contents. Parent folders are created as needed.",
                 ["path": str("File path relative to the project root"), "content": str("Complete file contents")],
                 required: ["path", "content"]),
            tool("edit_file", "Replace an exact string in a file. old_string must match exactly once unless replace_all is true. Prefer this over write_file for small changes.",
                 ["path": str("File path relative to the project root"), "old_string": str("Exact text to replace"), "new_string": str("Replacement text"), "replace_all": ["type": "boolean", "description": "Replace every occurrence"]],
                 required: ["path", "old_string", "new_string"]),
            tool("run_command", "Run a shell command in the project root (zsh login shell). Returns combined stdout/stderr and the exit code. Do not run interactive or long-lived server commands.",
                 ["command": str("Shell command to run"), "timeout_seconds": int("Timeout, default 120")],
                 required: ["command"]),
        ]
    }

    static func needsApproval(_ name: String) -> String? {
        switch name {
        case "write_file", "edit_file": "edit"
        case "run_command": "command"
        default: nil
        }
    }

    static func summary(name: String, input: [String: Any]) -> String {
        let path = input["path"] as? String ?? ""
        switch name {
        case "list_directory": return "List \(path.isEmpty ? "." : path)"
        case "read_file": return "Read \(path)"
        case "search_files": return "Search “\(input["pattern"] as? String ?? "")”"
        case "write_file": return "Write \(path)"
        case "edit_file": return "Edit \(path)"
        case "run_command": return "Run `\(input["command"] as? String ?? "")`"
        default: return name
        }
    }

    /// Validates required fields (eager input streaming disables server-side validation).
    static func validate(name: String, input: [String: Any]) -> String? {
        guard let def = definitions.first(where: { $0["name"] as? String == name }),
              let schema = def["input_schema"] as? [String: Any] else { return "Unknown tool \(name)" }
        let props = schema["properties"] as? [String: [String: Any]] ?? [:]
        for key in schema["required"] as? [String] ?? [] where input[key] == nil {
            return "Missing required parameter \(key)"
        }
        for (key, value) in input {
            guard let type = props[key]?["type"] as? String else { return "Unexpected parameter \(key)" }
            switch type {
            case "string" where !(value is String): return "\(key) must be a string"
            case "integer" where !(value is NSNumber): return "\(key) must be an integer"
            case "boolean" where !(value is Bool || value is NSNumber): return "\(key) must be a boolean"
            default: continue
            }
        }
        return nil
    }

    func resolve(_ path: String) throws -> URL {
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : root.appendingPathComponent(path)
        let std = url.standardizedFileURL
        guard std.path == root.path || std.path.hasPrefix(root.path + "/") else {
            throw ToolError("Path is outside the project: \(path)")
        }
        return std
    }

    struct ToolError: LocalizedError {
        let message: String
        init(_ m: String) { message = m }
        var errorDescription: String? { message }
    }

    func execute(name: String, input: [String: Any]) async throws -> String {
        switch name {
        case "list_directory":
            let url = try resolve(input["path"] as? String ?? ".")
            let items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey])
            let lines = items.filter { $0.lastPathComponent != ".git" && $0.lastPathComponent != ".DS_Store" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map { item -> String in
                    let v = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                    return v?.isDirectory == true ? item.lastPathComponent + "/" : "\(item.lastPathComponent) (\(v?.fileSize ?? 0) bytes)"
                }
            return lines.isEmpty ? "(empty directory)" : lines.joined(separator: "\n")

        case "read_file":
            let url = try resolve(input["path"] as? String ?? "")
            let text = try currentText(url) ?? String(contentsOf: url, encoding: .utf8)
            let all = text.components(separatedBy: "\n")
            let start = max(1, (input["start_line"] as? Int) ?? 1)
            let end = min(all.count, (input["end_line"] as? Int) ?? min(all.count, start + 1999))
            guard start <= max(1, end) else { return "(file has \(all.count) lines)" }
            var out = all[(start - 1)..<max(start - 1, end)].enumerated().map { "\(start + $0.offset)\t\($0.element)" }.joined(separator: "\n")
            if end < all.count { out += "\n… (\(all.count - end) more lines; use start_line to continue)" }
            return out.count > 200_000 ? String(out.prefix(200_000)) + "\n… (truncated)" : out

        case "search_files":
            guard let pattern = input["pattern"] as? String,
                  let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                throw ToolError("Invalid regular expression")
            }
            let globs = (input["glob"] as? String).map { [$0] } ?? []
            let rootURL = root
            let results = await Task.detached { SearchViewModel.search(root: rootURL, regex: regex, globs: globs) }.value
            var lines: [String] = []
            for file in results {
                let rel = String(file.url.path.dropFirst(root.path.count + 1))
                for m in file.matches { lines.append("\(rel):\(m.line): \(m.preview)") }
                if lines.count > 200 { break }
            }
            return lines.isEmpty ? "No matches" : lines.prefix(200).joined(separator: "\n")

        case "write_file":
            let url = try resolve(input["path"] as? String ?? "")
            let content = input["content"] as? String ?? ""
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let existed = FileManager.default.fileExists(atPath: url.path)
            try applyEdit(url, newText: content)
            return "\(existed ? "Updated" : "Created") \(input["path"] as? String ?? "") (\(content.components(separatedBy: "\n").count) lines)"

        case "edit_file":
            let url = try resolve(input["path"] as? String ?? "")
            let old = input["old_string"] as? String ?? ""
            let new = input["new_string"] as? String ?? ""
            let replaceAll = input["replace_all"] as? Bool ?? false
            guard !old.isEmpty else { throw ToolError("old_string must not be empty") }
            let text = try currentText(url) ?? String(contentsOf: url, encoding: .utf8)
            let count = text.components(separatedBy: old).count - 1
            guard count > 0 else { throw ToolError("old_string not found in file") }
            guard count == 1 || replaceAll else { throw ToolError("old_string matches \(count) times; add more context or set replace_all") }
            let updated: String
            if replaceAll {
                updated = text.replacingOccurrences(of: old, with: new)
            } else {
                let r = text.range(of: old)!
                updated = text.replacingCharacters(in: r, with: new)
            }
            try applyEdit(url, newText: updated)
            return "Edited \(input["path"] as? String ?? "") (\(replaceAll ? count : 1) replacement\(count == 1 || !replaceAll ? "" : "s"))"

        case "run_command":
            let command = input["command"] as? String ?? ""
            let timeout = Double((input["timeout_seconds"] as? Int) ?? 120)
            let result = try await runShell(command, timeout: timeout)
            Workspace.shared.refreshTree()
            return result

        default:
            throw ToolError("Unknown tool \(name)")
        }
    }

    private func openDocument(_ url: URL) -> CodeDocument? {
        Workspace.shared.tabs.compactMap(\.document).first { $0.url == url }
    }

    private func currentText(_ url: URL) -> String? {
        openDocument(url)?.text
    }

    /// Applies an edit through the open editor (so it's undoable) or to disk.
    private func applyEdit(_ url: URL, newText: String) throws {
        if let doc = openDocument(url), let tv = doc.textView {
            tv.applyExternalEdit(newText)
            doc.save()
        } else {
            try newText.write(to: url, atomically: true, encoding: .utf8)
            Workspace.shared.refreshTree()
        }
    }

    private func runShell(_ command: String, timeout: Double) async throws -> String {
        let rootURL = root
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: ShellEnvironment.shared.shell)
                p.arguments = ["-l", "-c", command]
                p.currentDirectoryURL = rootURL
                p.environment = ShellEnvironment.shared.environment
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                p.standardInput = FileHandle.nullDevice
                var data = Data()
                let reader = DispatchQueue(label: "claude.cmd.read")
                let group = DispatchGroup()
                group.enter()
                reader.async { data = pipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                do { try p.run() } catch {
                    continuation.resume(returning: "Failed to start: \(error.localizedDescription)")
                    return
                }
                let deadline = DispatchTime.now() + timeout
                var timedOut = false
                while p.isRunning {
                    if DispatchTime.now() > deadline { p.terminate(); timedOut = true; break }
                    usleep(50_000)
                }
                p.waitUntilExit()
                _ = group.wait(timeout: .now() + 2)
                var out = String(decoding: data, as: UTF8.self)
                if out.count > 30_000 { out = String(out.prefix(15_000)) + "\n… (output truncated) …\n" + String(out.suffix(15_000)) }
                let footer = timedOut ? "\n[timed out after \(Int(timeout))s]" : "\n[exit code \(p.terminationStatus)]"
                continuation.resume(returning: (out.isEmpty ? "(no output)" : out) + footer)
            }
        }
    }
}

extension CodeTextView {
    /// Replaces the whole buffer as a single undoable change.
    func applyExternalEdit(_ newText: String) {
        let full = NSRange(location: 0, length: (string as NSString).length)
        let sel = selectedRange()
        guard shouldChangeText(in: full, replacementString: newText) else { return }
        textStorage?.replaceCharacters(in: full, with: newText)
        textStorage?.setAttributes(typingAttributes, range: NSRange(location: 0, length: (newText as NSString).length))
        didChangeText()
        undoManager?.setActionName("Claude Edit")
        setSelectedRange(NSRange(location: min(sel.location, (newText as NSString).length), length: 0))
    }
}
