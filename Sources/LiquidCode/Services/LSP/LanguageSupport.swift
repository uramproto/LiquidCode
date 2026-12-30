import Foundation

/// Where a language tool comes from and how to install it.
enum ToolSource: Equatable {
    /// Ships with Xcode; run through `xcrun`.
    case xcrun
    /// npm packages LiquidCode installs into its own tools folder automatically.
    case npm([String])
    /// Homebrew formulae, installed in the terminal on request.
    case brew([String])
    /// Must already be on PATH (e.g. comes with an SDK).
    case path(hint: String)
}

struct ToolSpec {
    let binary: String
    var args: [String] = []
    let source: ToolSource
}

enum FormatterKind {
    case prettier(plugins: [String])
    case swiftFormat
    case clangFormat
    case python // ruff, else black
    case rustfmt
    case server // use the language server's textDocument/formatting
}

/// Built-in support for one language family: diagnostics through a language
/// server and formatting through a formatter or the server.
struct LanguageSupport: Identifiable {
    let id: String
    let name: String
    /// `Language.id`s this support handles.
    let languages: [String]
    let server: ToolSpec?
    let formatter: FormatterKind?
    /// Extra packages the formatter needs (Prettier and its plugins).
    var formatterSource: ToolSource? = nil
    /// LSP languageId for a file.
    var languageID: (URL) -> String = { _ in "plaintext" }
    var initializationOptions: (@MainActor (URL?) -> Any?)? = nil

    var symbol: String {
        switch id {
        case "typescript": "chevron.left.forwardslash.chevron.right"
        case "swift": "swift"
        case "python": "terminal"
        case "astro": "sparkles"
        case "web": "globe"
        case "rust": "gearshape.2"
        case "go": "g.circle"
        case "java", "kotlin": "cup.and.saucer"
        default: "curlybraces"
        }
    }

    // MARK: Registry

    static let prettierPackages = ["prettier", "prettier-plugin-astro", "prettier-plugin-svelte"]
    /// TypeScript 7 (the native port) no longer ships tsserver, which the
    /// TypeScript, Astro and Svelte servers need, so pin the 5.x line.
    static let typescriptPackage = "typescript@^5"

    static let all: [LanguageSupport] = [
        LanguageSupport(
            id: "typescript", name: "TypeScript & JavaScript", languages: ["typescript", "javascript"],
            server: ToolSpec(binary: "typescript-language-server", args: ["--stdio"], source: .npm(["typescript-language-server", typescriptPackage])),
            formatter: .prettier(plugins: []), formatterSource: .npm(prettierPackages),
            languageID: { url in
                switch url.pathExtension.lowercased() {
                case "tsx": "typescriptreact"
                case "jsx": "javascriptreact"
                case "js", "mjs", "cjs": "javascript"
                default: "typescript"
                }
            },
            initializationOptions: { root in
                ["tsserver": ["path": LanguageTools.typescriptSDK(root: root) + "/tsserver.js"]]
            }),
        LanguageSupport(
            id: "astro", name: "Astro", languages: ["astro"],
            server: ToolSpec(binary: "astro-ls", args: ["--stdio"], source: .npm(["@astrojs/language-server", typescriptPackage])),
            formatter: .prettier(plugins: ["prettier-plugin-astro"]), formatterSource: .npm(prettierPackages),
            languageID: { _ in "astro" },
            initializationOptions: { root in ["typescript": ["tsdk": LanguageTools.typescriptSDK(root: root)]] }),
        LanguageSupport(
            id: "svelte", name: "Svelte", languages: ["svelte"],
            server: ToolSpec(binary: "svelteserver", args: ["--stdio"], source: .npm(["svelte-language-server", typescriptPackage])),
            formatter: .prettier(plugins: ["prettier-plugin-svelte"]), formatterSource: .npm(prettierPackages),
            languageID: { _ in "svelte" }),
        LanguageSupport(
            id: "vue", name: "Vue (formatting)", languages: ["vue"],
            server: nil,
            formatter: .prettier(plugins: []), formatterSource: .npm(prettierPackages)),
        LanguageSupport(
            id: "swift", name: "Swift", languages: ["swift"],
            server: ToolSpec(binary: "sourcekit-lsp", source: .xcrun),
            formatter: .swiftFormat,
            languageID: { _ in "swift" }),
        LanguageSupport(
            id: "c", name: "C, C++ & Objective-C", languages: ["c"],
            server: ToolSpec(binary: "clangd", args: ["--background-index"], source: .xcrun),
            formatter: .clangFormat,
            languageID: { url in
                switch url.pathExtension.lowercased() {
                case "c", "h": "c"
                case "m": "objective-c"
                case "mm": "objective-cpp"
                default: "cpp"
                }
            }),
        LanguageSupport(
            id: "python", name: "Python", languages: ["python"],
            server: ToolSpec(binary: "pyright-langserver", args: ["--stdio"], source: .npm(["pyright"])),
            formatter: .python, formatterSource: .brew(["ruff"]),
            languageID: { _ in "python" }),
        LanguageSupport(
            id: "html", name: "HTML", languages: ["html"],
            server: ToolSpec(binary: "vscode-html-language-server", args: ["--stdio"], source: .npm(["vscode-langservers-extracted"])),
            formatter: .prettier(plugins: []), formatterSource: .npm(prettierPackages),
            languageID: { _ in "html" },
            initializationOptions: { _ in ["provideFormatter": true, "embeddedLanguages": ["css": true, "javascript": true]] }),
        LanguageSupport(
            id: "css", name: "CSS, SCSS & Less", languages: ["css"],
            server: ToolSpec(binary: "vscode-css-language-server", args: ["--stdio"], source: .npm(["vscode-langservers-extracted"])),
            formatter: .prettier(plugins: []), formatterSource: .npm(prettierPackages),
            languageID: { url in ["scss", "less"].contains(url.pathExtension.lowercased()) ? url.pathExtension.lowercased() : "css" },
            initializationOptions: { _ in ["provideFormatter": true] }),
        LanguageSupport(
            id: "json", name: "JSON", languages: ["json"],
            server: ToolSpec(binary: "vscode-json-language-server", args: ["--stdio"], source: .npm(["vscode-langservers-extracted"])),
            formatter: .prettier(plugins: []), formatterSource: .npm(prettierPackages),
            languageID: { url in url.pathExtension.lowercased() == "jsonc" ? "jsonc" : "json" },
            initializationOptions: { _ in ["provideFormatter": true] }),
        LanguageSupport(
            id: "yaml", name: "YAML", languages: ["yaml"],
            server: ToolSpec(binary: "yaml-language-server", args: ["--stdio"], source: .npm(["yaml-language-server"])),
            formatter: .prettier(plugins: []), formatterSource: .npm(prettierPackages),
            languageID: { _ in "yaml" }),
        LanguageSupport(
            id: "markdown", name: "Markdown (formatting)", languages: ["markdown"],
            server: nil,
            formatter: .prettier(plugins: []), formatterSource: .npm(prettierPackages)),
        LanguageSupport(
            id: "shell", name: "Shell Scripts", languages: ["shell"],
            server: ToolSpec(binary: "bash-language-server", args: ["start"], source: .npm(["bash-language-server"])),
            formatter: nil,
            languageID: { _ in "shellscript" }),
        LanguageSupport(
            id: "dockerfile", name: "Dockerfile", languages: ["dockerfile"],
            server: ToolSpec(binary: "docker-langserver", args: ["--stdio"], source: .npm(["dockerfile-language-server-nodejs"])),
            formatter: nil,
            languageID: { _ in "dockerfile" }),
        LanguageSupport(
            id: "php", name: "PHP", languages: ["php"],
            server: ToolSpec(binary: "intelephense", args: ["--stdio"], source: .npm(["intelephense"])),
            formatter: .server,
            languageID: { _ in "php" },
            initializationOptions: { _ in ["storagePath": LanguageTools.cacheDirectory.appendingPathComponent("intelephense").path] }),
        LanguageSupport(
            id: "go", name: "Go", languages: ["go"],
            server: ToolSpec(binary: "gopls", source: .brew(["go", "gopls"])),
            formatter: .server,
            languageID: { _ in "go" }),
        LanguageSupport(
            id: "rust", name: "Rust", languages: ["rust"],
            server: ToolSpec(binary: "rust-analyzer", source: .brew(["rust-analyzer"])),
            formatter: .rustfmt,
            languageID: { _ in "rust" }),
        LanguageSupport(
            id: "java", name: "Java", languages: ["java"],
            server: ToolSpec(binary: "jdtls", args: ["-data", "{cache}/jdtls-{project}"], source: .brew(["openjdk", "jdtls"])),
            formatter: .server,
            languageID: { _ in "java" }),
        LanguageSupport(
            id: "kotlin", name: "Kotlin", languages: ["kotlin"],
            server: ToolSpec(binary: "kotlin-language-server", source: .brew(["kotlin-language-server"])),
            formatter: .server,
            languageID: { _ in "kotlin" }),
        LanguageSupport(
            id: "lua", name: "Lua", languages: ["lua"],
            server: ToolSpec(binary: "lua-language-server", source: .brew(["lua-language-server"])),
            formatter: .server,
            languageID: { _ in "lua" }),
        LanguageSupport(
            id: "zig", name: "Zig", languages: ["zig"],
            server: ToolSpec(binary: "zls", source: .brew(["zls"])),
            formatter: .server,
            languageID: { _ in "zig" }),
        LanguageSupport(
            id: "dart", name: "Dart & Flutter", languages: ["dart"],
            server: ToolSpec(binary: "dart", args: ["language-server", "--protocol=lsp"], source: .path(hint: "Install the Dart or Flutter SDK")),
            formatter: .server,
            languageID: { _ in "dart" }),
    ]

    static func forLanguage(_ languageID: String) -> LanguageSupport? {
        all.first { $0.languages.contains(languageID) }
    }
}

/// Resolves and installs language tools.
enum LanguageTools {
    static var baseDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LiquidCode", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// npm prefix for tools LiquidCode installs itself.
    static var npmPrefix: URL { baseDirectory.appendingPathComponent("tools", isDirectory: true) }
    static var npmBin: URL { npmPrefix.appendingPathComponent("node_modules/.bin", isDirectory: true) }
    static var cacheDirectory: URL {
        let dir = baseDirectory.appendingPathComponent("cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated(unsafe) private static var xcrunCache: [String: String?] = [:]
    private static let lock = NSLock()

    /// Finds a binary: project node_modules, LiquidCode's tools, then PATH. Only `.xcrun`
    /// tools are looked up in Xcode: a miss there takes about half a second.
    static func resolve(_ binary: String, source: ToolSource, root: URL?) -> String? {
        let fm = FileManager.default
        if case .npm = source {
            if let root {
                let local = root.appendingPathComponent("node_modules/.bin/\(binary)").path
                if fm.isExecutableFile(atPath: local) { return local }
            }
            let ours = npmBin.appendingPathComponent(binary).path
            if fm.isExecutableFile(atPath: ours) { return ours }
        }
        if case .xcrun = source { return xcrunFind(binary) }
        return ShellEnvironment.shared.which(binary)
    }

    /// Blocks while `xcrun` runs (results are cached), so don't call it from a view body.
    static func xcrunFind(_ binary: String) -> String? {
        lock.lock()
        if let cached = xcrunCache[binary] { lock.unlock(); return cached }
        lock.unlock()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        p.arguments = ["--find", binary]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        var found: String?
        if (try? p.run()) != nil {
            p.waitUntilExit()
            let path = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if p.terminationStatus == 0, !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) { found = path }
        }
        lock.lock(); xcrunCache[binary] = found; lock.unlock()
        return found
    }

    /// Path to an npm package's main entry (for Prettier plugins).
    static func npmPackageEntry(_ package: String, root: URL?) -> String? {
        let dirs = [root?.appendingPathComponent("node_modules/\(package)"), npmPrefix.appendingPathComponent("node_modules/\(package)")].compactMap { $0 }
        for dir in dirs {
            let pkg = dir.appendingPathComponent("package.json")
            guard let data = try? Data(contentsOf: pkg),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            var main = json["main"] as? String
            if main == nil, let exports = json["exports"] as? [String: Any], let dot = exports["."] {
                if let s = dot as? String { main = s }
                else if let d = dot as? [String: Any] { main = (d["default"] as? String) ?? (d["import"] as? String) ?? (d["require"] as? String) }
            }
            let entry = dir.appendingPathComponent(main ?? "index.js").standardizedFileURL.path
            if FileManager.default.fileExists(atPath: entry) { return entry }
        }
        return nil
    }

    static func typescriptSDK(root: URL?) -> String {
        if let root {
            let local = root.appendingPathComponent("node_modules/typescript/lib")
            if FileManager.default.fileExists(atPath: local.path) { return local.path }
        }
        return npmPrefix.appendingPathComponent("node_modules/typescript/lib").path
    }

    static var npmPath: String? { ShellEnvironment.shared.which("npm") }

    /// Installs npm packages into LiquidCode's tools folder.
    static func installNPM(_ packages: [String]) async -> ProcessResult {
        guard let npm = npmPath else {
            return ProcessResult(status: 127, stdout: "", stderr: "npm wasn't found. Install Node.js (brew install node) and try again.")
        }
        try? FileManager.default.createDirectory(at: npmPrefix, withIntermediateDirectories: true)
        let pkgJSON = npmPrefix.appendingPathComponent("package.json")
        if !FileManager.default.fileExists(atPath: pkgJSON.path) {
            try? #"{"name":"liquidcode-tools","private":true}"#.write(to: pkgJSON, atomically: true, encoding: .utf8)
        }
        return await ProcessRunner.run(npm, ["install", "--prefix", npmPrefix.path, "--no-audit", "--no-fund", "--loglevel=error"] + packages,
                                       cwd: npmPrefix)
    }
}
