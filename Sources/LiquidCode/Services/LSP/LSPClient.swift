import Foundation

/// JSON-RPC 2.0 over stdio with LSP `Content-Length` framing.
final class LSPClient: @unchecked Sendable {
    struct RPCError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let name: String
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let errors = Pipe()
    private let lock = NSLock()
    private var buffer = Data()
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<Any?, Error>] = [:]
    private var stderrTail = ""
    private let writeQueue = DispatchQueue(label: "liquidcode.lsp.write")

    /// Server → client notifications (e.g. publishDiagnostics). Called on a background queue.
    var onNotification: (@Sendable (String, Any?) -> Void)?
    /// Server → client requests. Return the result (or nil for JSON null).
    var onRequest: (@Sendable (String, Any?) -> Any?)?
    var onExit: (@Sendable (Int32, String) -> Void)?

    init(name: String, executable: String, arguments: [String], directory: URL, environment: [String: String]) {
        self.name = name
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
    }

    var isRunning: Bool { process.isRunning }

    func start() throws {
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard !chunk.isEmpty else { return }
            self?.receive(chunk)
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard !chunk.isEmpty, let self else { return }
            self.lock.lock()
            self.stderrTail = String((self.stderrTail + String(decoding: chunk, as: UTF8.self)).suffix(4000))
            self.lock.unlock()
        }
        process.terminationHandler = { [weak self] p in
            guard let self else { return }
            self.output.fileHandleForReading.readabilityHandler = nil
            self.errors.fileHandleForReading.readabilityHandler = nil
            self.lock.lock()
            let waiting = self.pending
            self.pending.removeAll()
            let tail = self.stderrTail
            self.lock.unlock()
            for c in waiting.values { c.resume(throwing: RPCError(message: "\(self.name) exited")) }
            self.onExit?(p.terminationStatus, tail)
        }
        try process.run()
    }

    func stop() {
        guard process.isRunning else { return }
        Task {
            _ = try? await request("shutdown", nil, timeout: 2)
            notify("exit", nil)
            try? await Task.sleep(for: .milliseconds(500))
            if process.isRunning { process.terminate() }
        }
    }

    // MARK: Sending

    func request(_ method: String, _ params: Any?, timeout: TimeInterval = 30) async throws -> Any? {
        let id = allocateID()
        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            pending[id] = continuation
            lock.unlock()
            var msg: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method]
            if let params { msg["params"] = params }
            send(msg)
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let c = self.pending.removeValue(forKey: id)
                self.lock.unlock()
                c?.resume(throwing: RPCError(message: "\(method) timed out"))
            }
        }
    }

    private func allocateID() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let id = nextID
        nextID += 1
        return id
    }

    func notify(_ method: String, _ params: Any?) {
        var msg: [String: Any] = ["jsonrpc": "2.0", "method": method]
        if let params { msg["params"] = params }
        send(msg)
    }

    private func respond(id: Any, result: Any?) {
        send(["jsonrpc": "2.0", "id": id, "result": result ?? NSNull()])
    }

    private func send(_ message: [String: Any]) {
        guard let body = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
        var frame = Data("Content-Length: \(body.count)\r\n\r\n".utf8)
        frame.append(body)
        writeQueue.async { [weak self] in
            guard let self, self.process.isRunning else { return }
            try? self.input.fileHandleForWriting.write(contentsOf: frame)
        }
    }

    var recentStderr: String {
        lock.lock(); defer { lock.unlock() }
        return stderrTail
    }

    // MARK: Receiving

    private func receive(_ chunk: Data) {
        lock.lock()
        buffer.append(chunk)
        var messages: [[String: Any]] = []
        let separator = Data("\r\n\r\n".utf8)
        while let headerEnd = buffer.range(of: separator) {
            let header = String(decoding: buffer[buffer.startIndex..<headerEnd.lowerBound], as: UTF8.self)
            var length = -1
            for line in header.split(separator: "\r\n") {
                let parts = line.split(separator: ":", maxSplits: 1)
                if parts.count == 2, parts[0].lowercased() == "content-length" {
                    length = Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? -1
                }
            }
            let bodyStart = headerEnd.upperBound
            guard length >= 0, buffer.distance(from: bodyStart, to: buffer.endIndex) >= length else { break }
            let bodyEnd = buffer.index(bodyStart, offsetBy: length)
            if let obj = try? JSONSerialization.jsonObject(with: buffer[bodyStart..<bodyEnd]) as? [String: Any] {
                messages.append(obj)
            }
            buffer.removeSubrange(buffer.startIndex..<bodyEnd)
        }
        lock.unlock()
        messages.forEach(handle)
    }

    private func handle(_ msg: [String: Any]) {
        if let method = msg["method"] as? String {
            if let id = msg["id"] {
                respond(id: id, result: onRequest?(method, msg["params"]) ?? nil)
            } else {
                onNotification?(method, msg["params"])
            }
            return
        }
        guard let id = (msg["id"] as? NSNumber)?.intValue else { return }
        lock.lock()
        let continuation = pending.removeValue(forKey: id)
        lock.unlock()
        if let err = msg["error"] as? [String: Any] {
            continuation?.resume(throwing: RPCError(message: err["message"] as? String ?? "Request failed"))
        } else {
            let result = msg["result"]
            continuation?.resume(returning: result is NSNull ? nil : result)
        }
    }
}
