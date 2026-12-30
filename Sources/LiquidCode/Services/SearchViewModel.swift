import Foundation

struct SearchMatch: Identifiable, Hashable {
    let id = UUID()
    let line: Int
    let column: Int
    let preview: String
    let matchRange: Range<Int> // character offsets inside `preview`
}

struct SearchFileResult: Identifiable, Hashable {
    let url: URL
    let matches: [SearchMatch]
    var id: URL { url }
}

/// Workspace-wide text search, run off the main thread.
@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query = ""
    @Published var replacement = ""
    @Published var caseSensitive = false
    @Published var wholeWord = false
    @Published var useRegex = false
    @Published var includeGlob = ""
    @Published private(set) var results: [SearchFileResult] = []
    @Published private(set) var isSearching = false
    @Published private(set) var errorText: String?

    var root: URL? { didSet { results = [] } }
    private var task: Task<Void, Never>?

    var totalMatches: Int { results.reduce(0) { $0 + $1.matches.count } }

    func run() {
        task?.cancel()
        let q = query
        guard let root, !q.isEmpty else { results = []; isSearching = false; return }
        let pattern: String
        if useRegex { pattern = q } else { pattern = NSRegularExpression.escapedPattern(for: q) }
        let final = wholeWord ? "\\b\(pattern)\\b" : pattern
        guard let regex = try? NSRegularExpression(pattern: final, options: caseSensitive ? [] : [.caseInsensitive]) else {
            errorText = "Invalid regular expression"
            results = []
            return
        }
        errorText = nil
        isSearching = true
        let globs = includeGlob.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        task = Task.detached(priority: .userInitiated) {
            let found = SearchViewModel.search(root: root, regex: regex, globs: globs)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                self.results = found
                self.isSearching = false
            }
        }
    }

    func debouncedRun() {
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            run()
        }
    }

    nonisolated static func search(root: URL, regex: NSRegularExpression, globs: [String]) -> [SearchFileResult] {
        var out: [SearchFileResult] = []
        var total = 0
        for url in Workspace.enumerateFiles(root: root, limit: 30_000) {
            if Task.isCancelled { return out }
            if !globs.isEmpty && !globs.contains(where: { fnmatch($0, url.lastPathComponent, 0) == 0 || fnmatch($0, url.path, 0) == 0 }) { continue }
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000 else { continue }
            guard let data = try? Data(contentsOf: url), !data.prefix(1024).contains(0),
                  let text = String(data: data, encoding: .utf8) else { continue }
            var matches: [SearchMatch] = []
            var lineNo = 0
            text.enumerateLines { line, stop in
                lineNo += 1
                let ns = line as NSString
                for m in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).prefix(20) {
                    let start = max(0, m.range.location - 40)
                    let prefixTrimmed = start > 0
                    let previewNS = ns.substring(with: NSRange(location: start, length: min(ns.length - start, 200)))
                    let leading = previewNS.prefix { $0 == " " || $0 == "\t" }.count
                    let preview = (prefixTrimmed ? "…" : "") + previewNS.dropFirst(leading)
                    let offset = m.range.location - start - leading + (prefixTrimmed ? 1 : 0)
                    let lower = max(0, offset)
                    matches.append(SearchMatch(line: lineNo, column: m.range.location + 1, preview: String(preview),
                                               matchRange: lower..<max(lower, lower + m.range.length)))
                }
                if matches.count > 500 { stop = true }
            }
            if !matches.isEmpty {
                out.append(SearchFileResult(url: url, matches: matches))
                total += matches.count
                if total > 10_000 { break }
            }
        }
        return out.sorted { $0.url.path < $1.url.path }
    }

    func replaceAll() {
        guard !results.isEmpty, !query.isEmpty else { return }
        let pattern = useRegex ? query : NSRegularExpression.escapedPattern(for: query)
        guard let regex = try? NSRegularExpression(pattern: wholeWord ? "\\b\(pattern)\\b" : pattern,
                                                   options: caseSensitive ? [] : [.caseInsensitive]) else { return }
        let template = useRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        var count = 0
        for file in results {
            guard let text = try? String(contentsOf: file.url, encoding: .utf8) else { continue }
            let ns = text as NSString
            let replaced = regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: template)
            if replaced != text {
                try? replaced.write(to: file.url, atomically: true, encoding: .utf8)
                count += file.matches.count
            }
        }
        for tab in Workspace.shared.tabs { tab.document?.reloadIfChangedOnDisk(force: true) }
        Workspace.shared.toastMessage("Replaced \(count) occurrence\(count == 1 ? "" : "s")")
        run()
    }
}
