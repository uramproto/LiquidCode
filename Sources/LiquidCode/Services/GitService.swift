import Foundation

struct GitChange: Identifiable, Hashable {
    let path: String
    let originalPath: String?
    let code: Character // single-letter status for this side (M, A, D, R, U, ?)
    let staged: Bool
    var id: String { (staged ? "S:" : "W:") + path }
    var fileName: String { (path as NSString).lastPathComponent }
    var directory: String {
        let d = (path as NSString).deletingLastPathComponent
        return d
    }
    var label: String {
        switch code {
        case "?": "U"
        default: String(code)
        }
    }
    var description: String {
        switch code {
        case "M": "Modified"
        case "A": "Added"
        case "D": "Deleted"
        case "R": "Renamed"
        case "C": "Copied"
        case "U": "Conflict"
        case "?": "Untracked"
        default: String(code)
        }
    }
}

struct GitCommit: Identifiable, Hashable {
    let hash: String
    let author: String
    let relativeDate: String
    let subject: String
    var id: String { hash }
}

struct GitStatus {
    var branch: String = ""
    var upstream: String?
    var ahead = 0
    var behind = 0
    var noCommits = false
    var staged: [GitChange] = []
    var unstaged: [GitChange] = []
}

/// Thin wrapper over the git command line.
struct GitService {
    let root: URL

    static var gitPath: String {
        ShellEnvironment.shared.which("git") ?? "/usr/bin/git"
    }

    /// Environment that injects GitHub credentials without exposing them in argv
    /// and without touching the user's git config.
    @MainActor
    static func authEnvironment() -> [String: String] {
        var env: [String: String] = ["GIT_TERMINAL_PROMPT": "0"]
        guard let token = GitHubAuth.shared.token else { return env }
        let login = GitHubAuth.shared.user?.login ?? "x-access-token"
        let basic = Data("\(login):\(token)".utf8).base64EncodedString()
        env["GIT_CONFIG_COUNT"] = "2"
        env["GIT_CONFIG_KEY_0"] = "http.https://github.com/.extraheader"
        env["GIT_CONFIG_VALUE_0"] = "AUTHORIZATION: basic \(basic)"
        env["GIT_CONFIG_KEY_1"] = "credential.https://github.com.helper"
        env["GIT_CONFIG_VALUE_1"] = ""
        return env
    }

    func run(_ args: [String], env: [String: String] = [:]) async -> ProcessResult {
        await ProcessRunner.run(GitService.gitPath, args, cwd: root, env: env.merging(["GIT_TERMINAL_PROMPT": "0"]) { a, _ in a })
    }

    func isRepository() async -> Bool {
        let r = await run(["rev-parse", "--is-inside-work-tree"])
        return r.ok && r.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
    }

    func status() async -> GitStatus {
        let r = await run(["status", "--porcelain=v1", "-b", "-z", "-uall"])
        var status = GitStatus()
        guard r.ok else { return status }
        var entries = r.stdout.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        if let first = entries.first, first.hasPrefix("## ") {
            parseBranch(String(first.dropFirst(3)), into: &status)
            entries.removeFirst()
        }
        var i = 0
        while i < entries.count {
            let entry = entries[i]
            i += 1
            guard entry.count >= 3 else { continue }
            let chars = Array(entry)
            let x = chars[0], y = chars[1]
            let path = String(entry.dropFirst(3))
            var original: String?
            if x == "R" || x == "C" || y == "R" || y == "C", i < entries.count {
                original = entries[i]
                i += 1
            }
            if x == "?" && y == "?" {
                status.unstaged.append(GitChange(path: path, originalPath: nil, code: "?", staged: false))
                continue
            }
            let conflict = x == "U" || y == "U" || (x == "A" && y == "A") || (x == "D" && y == "D")
            if conflict {
                status.unstaged.append(GitChange(path: path, originalPath: original, code: "U", staged: false))
                continue
            }
            if x != " " { status.staged.append(GitChange(path: path, originalPath: original, code: x, staged: true)) }
            if y != " " { status.unstaged.append(GitChange(path: path, originalPath: original, code: y, staged: false)) }
        }
        return status
    }

    private func parseBranch(_ line: String, into status: inout GitStatus) {
        var line = line
        if line.hasPrefix("No commits yet on ") {
            status.noCommits = true
            status.branch = String(line.dropFirst("No commits yet on ".count))
            return
        }
        if let bracket = line.range(of: " [") {
            let info = line[bracket.upperBound...].dropLast()
            for part in info.split(separator: ",") {
                let p = part.trimmingCharacters(in: .whitespaces)
                if p.hasPrefix("ahead ") { status.ahead = Int(p.dropFirst(6)) ?? 0 }
                if p.hasPrefix("behind ") { status.behind = Int(p.dropFirst(7)) ?? 0 }
            }
            line = String(line[..<bracket.lowerBound])
        }
        if let dots = line.range(of: "...") {
            status.branch = String(line[..<dots.lowerBound])
            status.upstream = String(line[dots.upperBound...])
        } else {
            status.branch = line == "HEAD (no branch)" ? "detached" : line
        }
    }

    func branches() async -> [String] {
        let r = await run(["for-each-ref", "--format=%(refname:short)", "refs/heads"])
        return r.stdout.split(separator: "\n").map(String.init)
    }

    func remoteBranches() async -> [String] {
        let r = await run(["for-each-ref", "--format=%(refname:short)", "refs/remotes"])
        return r.stdout.split(separator: "\n").map(String.init).filter { !$0.hasSuffix("/HEAD") }
    }

    func log(limit: Int = 50) async -> [GitCommit] {
        let r = await run(["log", "-n", "\(limit)", "--pretty=format:%h%x1f%an%x1f%ar%x1f%s"])
        guard r.ok else { return [] }
        return r.stdout.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 4 else { return nil }
            return GitCommit(hash: f[0], author: f[1], relativeDate: f[2], subject: f[3])
        }
    }

    func remotes() async -> [String: String] {
        let r = await run(["remote", "-v"])
        var map: [String: String] = [:]
        for line in r.stdout.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == "\t" || $0 == " " })
            if parts.count >= 2 { map[String(parts[0])] = String(parts[1]) }
        }
        return map
    }

    func diff(path: String, staged: Bool, untracked: Bool) async -> String {
        if untracked {
            let r = await run(["diff", "--no-index", "--no-color", "--", "/dev/null", path])
            return r.stdout
        }
        var args = ["diff", "--no-color"]
        if staged { args.append("--cached") }
        args += ["--", path]
        return await run(args).stdout
    }

    func showCommit(_ hash: String) async -> String {
        await run(["show", "--no-color", "--stat", "--patch", hash]).stdout
    }

    func configValue(_ key: String) async -> String? {
        let r = await run(["config", "--get", key])
        let v = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.ok && !v.isEmpty ? v : nil
    }
}
