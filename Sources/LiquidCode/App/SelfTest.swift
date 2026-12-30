import AppKit

/// `LiquidCode --self-test` verifies grammars and core services without UI.
enum SelfTest {
    @MainActor
    static func run() -> Int32 {
        var failures = 0
        for lang in Language.all {
            var expected = lang.extraRules.count + lang.postRules.count
            if lang.functionCalls { expected += 1 }
            if lang.capitalizedAreTypes { expected += 1 }
            expected += 1 // numbers
            if !lang.types.isEmpty { expected += 1 }
            if !lang.constants.isEmpty { expected += 1 }
            if !lang.keywords.isEmpty { expected += 1 }
            let c = lang.compiled
            let got = c.rules.count + c.postRules.count
            let scOK = (lang.stringPatterns.isEmpty && lang.lineComment == nil && lang.blockComment == nil) || c.stringsAndComments != nil
            if got != expected || !scOK {
                print("FAIL \(lang.id): rules \(got)/\(expected), strings+comments \(scOK)")
                failures += 1
            } else {
                print("ok   \(lang.id)")
            }
        }
        // Highlight a sample to make sure nothing traps.
        let tv = NSTextView(frame: .zero)
        tv.string = "import Foo\n// comment \"x\"\nlet s = \"http://a\" + 42 /* b */\n@MainActor func f() {}\n"
        SyntaxHighlighter.highlight(tv, language: .swift, theme: .liquid)
        print("ok   highlighter")
        let files = Workspace.enumerateFiles(root: URL(fileURLWithPath: FileManager.default.currentDirectoryPath), limit: 100)
        print("ok   enumerate (\(files.count) files)")
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0 ? 0 : 1
    }
}

/// `LiquidCode --lsp-test <folder> <file>…` opens files through the real language
/// services, prints the diagnostics each server reports, then formats each file.
enum LSPSelfTest {
    @MainActor
    static func run(folder: String, files: [String]) async -> Int32 {
        let ws = Workspace.shared
        LanguageServices.shared.start()
        ws.openFolder(URL(fileURLWithPath: folder))
        for f in files { ws.openFile(URL(fileURLWithPath: f)) }
        let docs = ws.tabs.compactMap(\.document)
        print("opened: \(docs.map { "\($0.url.lastPathComponent) [\($0.language.id)]" })")

        // Wait for every file to get diagnostics (or time out).
        let deadline = Date().addingTimeInterval(150)
        while Date() < deadline {
            try? await Task.sleep(for: .seconds(1))
            if docs.allSatisfy({ !LanguageServices.shared.diagnostics(for: $0.url).isEmpty }) { break }
        }
        for support in LanguageSupport.all where LanguageServices.shared.states[support.id] != nil {
            print("server \(support.id): \(LanguageServices.shared.states[support.id]!.label)")
        }
        var failures = 0
        for doc in docs {
            let diags = LanguageServices.shared.diagnostics(for: doc.url)
            print("\n== \(doc.url.lastPathComponent): \(diags.count) diagnostic(s)")
            for d in diags.prefix(5) {
                print("  L\(d.line + 1):\(d.character + 1) sev\(d.severity) [\(d.source ?? "-")] \(d.message.split(separator: "\n").first ?? "")")
            }
            if diags.isEmpty { failures += 1 }
            let before = doc.text
            let changed = await LanguageServices.shared.format(doc, quiet: false)
            print("  format: \(changed ? "changed" : "unchanged")")
            if changed {
                print("  --- formatted ---")
                print(doc.text.split(separator: "\n", omittingEmptySubsequences: false).prefix(8).map { "  | \($0)" }.joined(separator: "\n"))
            }
            _ = before
        }
        if let toast = ws.toast { print("\nlast toast: \(toast.message)") }
        print(ws.outputLog.suffix(8).joined(separator: "\n"))
        return failures == 0 ? 0 : 1
    }
}
