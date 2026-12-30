import Foundation

/// Minimal client for the Discord desktop app's local RPC socket
/// (`$TMPDIR/discord-ipc-N`). Frames are: opcode (UInt32 LE), length (UInt32 LE), JSON.
final class DiscordIPC: @unchecked Sendable {
    enum Opcode: UInt32 {
        case handshake = 0, frame = 1, close = 2, ping = 3, pong = 4
    }

    enum Event {
        case ready(username: String?)
        case closed(reason: String?)
        case error(String)
    }

    private let queue = DispatchQueue(label: "liquidcode.discord.ipc")
    private let lock = NSLock()
    private var fd: Int32 = -1
    private var generation = 0
    var onEvent: (@Sendable (Event) -> Void)?

    var isConnected: Bool {
        lock.lock(); defer { lock.unlock() }
        return fd >= 0
    }

    // MARK: Connection

    func connect(clientID: String) {
        queue.async { [self] in
            guard !isConnected else { return }
            guard let socket = openSocket() else {
                onEvent?(.closed(reason: "Discord isn't running"))
                return
            }
            lock.lock()
            fd = socket
            generation += 1
            let gen = generation
            lock.unlock()

            guard send(.handshake, ["v": 1, "client_id": clientID]) else {
                close(reason: "Handshake failed")
                return
            }
            let reader = Thread { [weak self] in self?.readLoop(generation: gen) }
            reader.name = "liquidcode.discord.reader"
            reader.start()
        }
    }

    func disconnect() {
        queue.async { [self] in close(reason: nil) }
    }

    /// Sets (or clears, when nil) the user's activity.
    func setActivity(_ activity: [String: Any]?) {
        queue.async { [self] in
            guard isConnected else { return }
            var args: [String: Any] = ["pid": Int(ProcessInfo.processInfo.processIdentifier)]
            if let activity { args["activity"] = activity }
            _ = send(.frame, ["cmd": "SET_ACTIVITY", "args": args, "nonce": UUID().uuidString])
        }
    }

    private func socketDirectories() -> [String] {
        var dirs: [String] = []
        if let t = ProcessInfo.processInfo.environment["TMPDIR"] { dirs.append(t) }
        dirs.append(NSTemporaryDirectory())
        if let t = confstrTempDir() { dirs.append(t) }
        dirs.append("/tmp/")
        var seen = Set<String>()
        return dirs.map { $0.hasSuffix("/") ? $0 : $0 + "/" }.filter { seen.insert($0).inserted }
    }

    private func confstrTempDir() -> String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0 else { return nil }
        return String(cString: buffer)
    }

    private func openSocket() -> Int32? {
        for dir in socketDirectories() {
            for i in 0..<10 {
                let path = "\(dir)discord-ipc-\(i)"
                guard FileManager.default.fileExists(atPath: path) else { continue }
                let s = socket(AF_UNIX, SOCK_STREAM, 0)
                guard s >= 0 else { continue }
                var noSigPipe: Int32 = 1
                setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
                var addr = sockaddr_un()
                addr.sun_family = sa_family_t(AF_UNIX)
                let bytes = Array(path.utf8)
                guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { Darwin.close(s); continue }
                withUnsafeMutableBytes(of: &addr.sun_path) { raw in
                    raw.copyBytes(from: bytes)
                    raw[bytes.count] = 0
                }
                let ok = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
                    }
                }
                if ok { return s }
                Darwin.close(s)
            }
        }
        return nil
    }

    private func close(reason: String?) {
        lock.lock()
        let s = fd
        fd = -1
        generation += 1
        lock.unlock()
        guard s >= 0 else { return }
        Darwin.shutdown(s, SHUT_RDWR)
        Darwin.close(s)
        onEvent?(.closed(reason: reason))
    }

    // MARK: Framing

    @discardableResult
    private func send(_ op: Opcode, _ payload: [String: Any]) -> Bool {
        guard let json = try? JSONSerialization.data(withJSONObject: payload) else { return false }
        var frame = Data()
        var opLE = op.rawValue.littleEndian
        var lenLE = UInt32(json.count).littleEndian
        frame.append(Data(bytes: &opLE, count: 4))
        frame.append(Data(bytes: &lenLE, count: 4))
        frame.append(json)
        lock.lock()
        let s = fd
        lock.unlock()
        guard s >= 0 else { return false }
        return frame.withUnsafeBytes { raw -> Bool in
            var sent = 0
            while sent < raw.count {
                let n = Darwin.write(s, raw.baseAddress!.advanced(by: sent), raw.count - sent)
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }

    private func readFully(_ s: Int32, _ count: Int) -> Data? {
        var data = Data(count: count)
        var got = 0
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            while got < count {
                let n = Darwin.read(s, raw.baseAddress!.advanced(by: got), count - got)
                if n <= 0 { return false }
                got += n
            }
            return true
        }
        return ok ? data : nil
    }

    private func readLoop(generation gen: Int) {
        while true {
            lock.lock()
            let s = fd
            let current = generation
            lock.unlock()
            guard s >= 0, current == gen else { return }
            guard let header = readFully(s, 8) else { break }
            let op = header.withUnsafeBytes { UInt32(littleEndian: $0.load(fromByteOffset: 0, as: UInt32.self)) }
            let len = Int(header.withUnsafeBytes { UInt32(littleEndian: $0.load(fromByteOffset: 4, as: UInt32.self)) })
            guard len < 1_000_000, let body = len > 0 ? readFully(s, len) : Data() else { break }
            let obj = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
            switch Opcode(rawValue: op) {
            case .frame:
                switch obj["evt"] as? String {
                case "READY":
                    let user = ((obj["data"] as? [String: Any])?["user"] as? [String: Any])
                    let name = (user?["global_name"] as? String) ?? (user?["username"] as? String)
                    onEvent?(.ready(username: name))
                case "ERROR":
                    let msg = (obj["data"] as? [String: Any])?["message"] as? String ?? "Unknown error"
                    onEvent?(.error(msg))
                default:
                    break
                }
            case .ping:
                queue.async { [self] in _ = send(.pong, obj) }
            case .close:
                let msg = obj["message"] as? String
                queue.async { [self] in close(reason: msg ?? "Discord closed the connection") }
                return
            default:
                break
            }
        }
        queue.async { [self] in
            lock.lock()
            let stale = generation != gen
            lock.unlock()
            if !stale { close(reason: "Lost connection to Discord") }
        }
    }
}
