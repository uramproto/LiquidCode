import Foundation

/// GUI apps launched from Finder get a minimal PATH. This resolves the user's
/// login-shell environment once so git, claude, node, etc. are found.
final class ShellEnvironment: @unchecked Sendable {
    static let shared = ShellEnvironment()

    private let lock = NSLock()
    private var cached: [String: String]?

    var shell: String { ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh" }

    func warmUp() {
        DispatchQueue.global(qos: .utility).async { _ = self.environment }
    }

    var environment: [String: String] {
        lock.lock()
        if let cached { lock.unlock(); return cached }
        lock.unlock()
        var env = ProcessInfo.processInfo.environment
        if let path = loginShellPath() { env["PATH"] = path }
        let extras = ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin", NSHomeDirectory() + "/.claude/local"]
        var parts = (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        for e in extras where !parts.contains(e) { parts.append(e) }
        env["PATH"] = parts.joined(separator: ":")
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        lock.lock(); cached = env; lock.unlock()
        return env
    }

    private func loginShellPath() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: shell)
        p.arguments = ["-l", "-i", "-c", "printf '__LCPATH__%s__LCPATH__' \"$PATH\""]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(5)
        while p.isRunning && Date() < deadline { usleep(20_000) }
        if p.isRunning { p.terminate(); return nil }
        let s = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard let r1 = s.range(of: "__LCPATH__"), let r2 = s.range(of: "__LCPATH__", range: r1.upperBound..<s.endIndex) else { return nil }
        return String(s[r1.upperBound..<r2.lowerBound])
    }

    /// Finds an executable on the resolved PATH.
    func which(_ name: String) -> String? {
        if name.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: name) ? name : nil }
        for dir in (environment["PATH"] ?? "").split(separator: ":") {
            let candidate = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }
}

struct ProcessResult {
    let status: Int32
    let stdout: String
    let stderr: String
    var ok: Bool { status == 0 }
    var combined: String { [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n") }
}

enum ProcessRunner {
    /// Runs a process to completion off the main thread.
    static func run(_ executable: String, _ args: [String], cwd: URL?, env extra: [String: String] = [:], input: String? = nil) async -> ProcessResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: executable)
                p.arguments = args
                if let cwd { p.currentDirectoryURL = cwd }
                var env = ShellEnvironment.shared.environment
                extra.forEach { env[$0.key] = $0.value }
                p.environment = env
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                let inPipe = Pipe()
                p.standardInput = input == nil ? FileHandle.nullDevice : inPipe
                var outData = Data(), errData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                group.enter()
                DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                do {
                    try p.run()
                } catch {
                    continuation.resume(returning: ProcessResult(status: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }
                if let input {
                    inPipe.fileHandleForWriting.write(Data(input.utf8))
                    try? inPipe.fileHandleForWriting.close()
                }
                p.waitUntilExit()
                group.wait()
                continuation.resume(returning: ProcessResult(
                    status: p.terminationStatus,
                    stdout: String(decoding: outData, as: UTF8.self),
                    stderr: String(decoding: errData, as: UTF8.self)))
            }
        }
    }
}
