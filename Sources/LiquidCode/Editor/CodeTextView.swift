import AppKit

/// NSTextView with code-editing behaviours: auto-indent, bracket pairing,
/// comment toggling, line moves, current-line and bracket-match highlights.
final class CodeTextView: NSTextView {
    var language: Language = .plainText
    var indentUnit = "    "
    var autoClosePairs = true
    var highlightCurrentLine = true
    var onTextChange: ((String) -> Void)?

    private static let pairs: [Character: Character] = ["(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'", "`": "`"]
    private static let closers: Set<Character> = [")", "]", "}", "\"", "'", "`"]
    private var bracketHighlight: [NSRange] = []

    /// Language-server diagnostics mapped to text ranges (see EditorDiagnostics.swift).
    var diagnosticRanges: [(range: NSRange, severity: Int, message: String)] = []
    /// 1-based line → most severe diagnostic severity on that line (for the gutter).
    var diagnosticLines: [Int: Int] = [:]
    var diagnosticTracking: NSTrackingArea?

    var currentLineColor: NSColor {
        NSColor(name: nil) { a in
            a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.045)
        }
    }

    private var nsString: NSString { string as NSString }

    // MARK: Drawing

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard highlightCurrentLine, selectedRange().length == 0, let lm = layoutManager, let tc = textContainer else { return }
        let loc = min(selectedRange().location, nsString.length)
        var lineRect: NSRect
        if loc == nsString.length && (nsString.length == 0 || nsString.character(at: nsString.length - 1) == 10) {
            lineRect = lm.extraLineFragmentRect
            if lineRect == .zero, nsString.length == 0 {
                lineRect = NSRect(x: 0, y: 0, width: bounds.width, height: font?.boundingRectForFont.height ?? 16)
            }
        } else {
            let glyph = lm.glyphIndexForCharacter(at: min(loc, max(0, nsString.length - 1)))
            let paragraph = nsString.paragraphRange(for: NSRange(location: min(loc, max(0, nsString.length - 1)), length: 0))
            let glyphRange = lm.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
            lineRect = lm.boundingRect(forGlyphRange: glyphRange.length > 0 ? glyphRange : NSRange(location: glyph, length: 0), in: tc)
        }
        lineRect.origin.x = 0
        lineRect.size.width = max(bounds.width, rect.maxX)
        lineRect.origin.y += textContainerOrigin.y
        currentLineColor.setFill()
        lineRect.fill()
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        needsDisplay = true
        if !stillSelecting { updateBracketMatch() }
    }

    // MARK: External updates

    func replaceAllText(_ text: String) {
        let sel = selectedRange()
        let visible = enclosingScrollView?.contentView.bounds.origin
        string = text
        textStorage?.setAttributes(typingAttributes, range: NSRange(location: 0, length: nsString.length))
        let loc = min(sel.location, nsString.length)
        setSelectedRange(NSRange(location: loc, length: 0))
        if let visible { enclosingScrollView?.contentView.scroll(to: visible) }
        onTextChange?(text)
        (delegate as? CodeEditorCoordinator)?.rehighlight(immediate: true)
    }

    func goTo(line: Int, column: Int = 1) {
        var current = 1
        var index = 0
        let s = nsString
        while current < line && index < s.length {
            let r = s.lineRange(for: NSRange(location: index, length: 0))
            index = NSMaxRange(r)
            current += 1
        }
        let lineRange = s.lineRange(for: NSRange(location: min(index, s.length), length: 0))
        let target = min(index + max(0, column - 1), max(lineRange.location, NSMaxRange(lineRange) - (NSMaxRange(lineRange) > lineRange.location ? 1 : 0)))
        let r = NSRange(location: min(target, s.length), length: 0)
        window?.makeFirstResponder(self)
        setSelectedRange(r)
        scrollRangeToVisible(r)
        showFindIndicator(for: s.lineRange(for: r))
    }

    // MARK: Typing

    private func leadingWhitespace(ofLineAt location: Int) -> String {
        let lineRange = nsString.lineRange(for: NSRange(location: location, length: 0))
        let line = nsString.substring(with: lineRange)
        return String(line.prefix { $0 == " " || $0 == "\t" })
    }

    private func char(at i: Int) -> Character? {
        guard i >= 0, i < nsString.length else { return nil }
        return Character(UnicodeScalar(nsString.character(at: i)) ?? " ")
    }

    override func insertNewline(_ sender: Any?) {
        let sel = selectedRange()
        let indent = leadingWhitespace(ofLineAt: sel.location)
        let before = lastNonSpaceChar(before: sel.location)
        let after = char(at: NSMaxRange(sel))
        var insertion = "\n" + indent
        var caretOffset = insertion.count
        if let before, language.indentAfter.contains(before) {
            insertion += indentUnit
            caretOffset = insertion.count
            if let after, let expected = CodeTextView.pairs[before], expected == after, CodeTextView.closers.contains(after) {
                insertion += "\n" + indent
            }
        }
        insertText(insertion, replacementRange: sel)
        setSelectedRange(NSRange(location: sel.location + (insertion as NSString).substring(to: min(caretOffset, insertion.count)).utf16.count, length: 0))
    }

    private func lastNonSpaceChar(before location: Int) -> Character? {
        var i = location - 1
        let lineStart = nsString.lineRange(for: NSRange(location: location, length: 0)).location
        while i >= lineStart {
            if let c = char(at: i), c != " " && c != "\t" { return c }
            i -= 1
        }
        return nil
    }

    override func insertTab(_ sender: Any?) {
        let sel = selectedRange()
        if sel.length > 0, nsString.substring(with: sel).contains("\n") {
            shiftLines(indent: true)
        } else if indentUnit == "\t" {
            insertText("\t", replacementRange: sel)
        } else {
            let lineStart = nsString.lineRange(for: NSRange(location: sel.location, length: 0)).location
            let col = sel.location - lineStart
            let n = indentUnit.count - (col % indentUnit.count)
            insertText(String(repeating: " ", count: n), replacementRange: sel)
        }
    }

    override func insertBacktab(_ sender: Any?) {
        shiftLines(indent: false)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard autoClosePairs, let s = string as? String, s.count == 1, let c = s.first else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }
        let sel = selectedRange()
        let next = char(at: sel.location)
        // Type over an auto-inserted closer.
        if sel.length == 0, CodeTextView.closers.contains(c), next == c {
            setSelectedRange(NSRange(location: sel.location + 1, length: 0))
            return
        }
        if let close = CodeTextView.pairs[c] {
            let isQuote = c == "\"" || c == "'" || c == "`"
            let prev = char(at: sel.location - 1)
            if sel.length > 0 {
                // Wrap the selection.
                let inner = nsString.substring(with: sel)
                super.insertText("\(c)\(inner)\(close)", replacementRange: sel)
                setSelectedRange(NSRange(location: sel.location + 1, length: (inner as NSString).length))
                return
            }
            let nextIsWordish = next.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false
            let prevIsWordish = prev.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false
            if !nextIsWordish && !(isQuote && prevIsWordish) {
                super.insertText("\(c)\(close)", replacementRange: sel)
                setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                return
            }
        }
        // Auto-outdent a closing brace typed on an otherwise blank line.
        if c == "}" || c == "]" || c == ")", sel.length == 0 {
            let lineRange = nsString.lineRange(for: NSRange(location: sel.location, length: 0))
            let beforeCaret = nsString.substring(with: NSRange(location: lineRange.location, length: sel.location - lineRange.location))
            if !beforeCaret.isEmpty, beforeCaret.allSatisfy({ $0 == " " || $0 == "\t" }) {
                let trimmed = String(beforeCaret.dropLast(min(indentUnit.count, beforeCaret.count)))
                super.insertText(trimmed + String(c), replacementRange: NSRange(location: lineRange.location, length: sel.location - lineRange.location))
                return
            }
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        if sel.length == 0, sel.location > 0, autoClosePairs,
           let prev = char(at: sel.location - 1), let next = char(at: sel.location),
           CodeTextView.pairs[prev] == next {
            insertText("", replacementRange: NSRange(location: sel.location - 1, length: 2))
            return
        }
        // Soft-tab backspace.
        if sel.length == 0, indentUnit != "\t", sel.location > 0 {
            let lineStart = nsString.lineRange(for: NSRange(location: sel.location, length: 0)).location
            let before = nsString.substring(with: NSRange(location: lineStart, length: sel.location - lineStart))
            if !before.isEmpty, before.allSatisfy({ $0 == " " }) {
                let n = ((before.count - 1) % indentUnit.count) + 1
                insertText("", replacementRange: NSRange(location: sel.location - n, length: n))
                return
            }
        }
        super.deleteBackward(sender)
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .option || flags == [.option, .numericPad, .function] || flags == [.option, .function] || flags == [.option, .numericPad] {
            if event.keyCode == 126 { moveLines(up: true); return }
            if event.keyCode == 125 { moveLines(up: false); return }
        }
        if flags.contains(.option) && flags.contains(.shift) && !flags.contains(.command) {
            if event.keyCode == 126 || event.keyCode == 125 { duplicateLines(); return }
        }
        if flags.contains(.command) && flags.contains(.shift) && event.charactersIgnoringModifiers?.lowercased() == "k" {
            deleteLines(); return
        }
        super.keyDown(with: event)
    }

    // MARK: Line operations

    private func selectedLinesRange() -> NSRange {
        nsString.lineRange(for: selectedRange())
    }

    private func replace(_ range: NSRange, with text: String, select newSelection: NSRange) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(newSelection)
    }

    func shiftLines(indent: Bool) {
        let range = selectedLinesRange()
        let text = nsString.substring(with: range)
        var lines = text.components(separatedBy: "\n")
        let trailingNewline = text.hasSuffix("\n")
        if trailingNewline { lines.removeLast() }
        lines = lines.map { line in
            if indent { return line.isEmpty ? line : indentUnit + line }
            if line.hasPrefix("\t") { return String(line.dropFirst()) }
            let spaces = line.prefix { $0 == " " }.count
            return String(line.dropFirst(min(spaces, indentUnit == "\t" ? 4 : indentUnit.count)))
        }
        let result = lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        replace(range, with: result, select: NSRange(location: range.location, length: (result as NSString).length - (trailingNewline ? 1 : 0)))
    }

    @objc func toggleComment(_ sender: Any?) {
        let range = selectedLinesRange()
        let text = nsString.substring(with: range)
        let trailingNewline = text.hasSuffix("\n")
        var lines = text.components(separatedBy: "\n")
        if trailingNewline { lines.removeLast() }
        if let lc = language.lineComment {
            let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let allCommented = !nonEmpty.isEmpty && nonEmpty.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix(lc) }
            let minIndent = nonEmpty.map { $0.prefix { $0 == " " || $0 == "\t" }.count }.min() ?? 0
            lines = lines.map { line in
                guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return line }
                if allCommented {
                    guard let r = line.range(of: lc) else { return line }
                    var out = line
                    out.removeSubrange(r)
                    if out[r.lowerBound...].hasPrefix(" ") { out.remove(at: r.lowerBound) }
                    return out
                }
                let idx = line.index(line.startIndex, offsetBy: minIndent)
                return String(line[..<idx]) + lc + " " + String(line[idx...])
            }
            let result = lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")
            replace(range, with: result, select: NSRange(location: range.location, length: (result as NSString).length - (trailingNewline ? 1 : 0)))
        } else if let (open, close) = language.blockComment {
            let body = trailingNewline ? String(text.dropLast()) : text
            let trimmed = body.trimmingCharacters(in: .whitespaces)
            let result: String
            if trimmed.hasPrefix(open) && trimmed.hasSuffix(close) {
                result = body.replacingOccurrences(of: open + " ", with: "", options: [], range: body.range(of: open + " ") ?? body.range(of: open))
                    .replacingOccurrences(of: " " + close, with: "")
                    .replacingOccurrences(of: open, with: "").replacingOccurrences(of: close, with: "")
            } else {
                result = "\(open) \(body) \(close)"
            }
            let final = result + (trailingNewline ? "\n" : "")
            replace(range, with: final, select: NSRange(location: range.location, length: (result as NSString).length))
        }
    }

    func moveLines(up: Bool) {
        let range = selectedLinesRange()
        let sel = selectedRange()
        if up {
            guard range.location > 0 else { return }
            let prev = nsString.lineRange(for: NSRange(location: range.location - 1, length: 0))
            var current = nsString.substring(with: range)
            var previous = nsString.substring(with: prev)
            if !current.hasSuffix("\n") { current += "\n"; previous = String(previous.dropLast()) }
            let combined = NSRange(location: prev.location, length: prev.length + range.length)
            replace(combined, with: current + previous, select: NSRange(location: sel.location - prev.length, length: sel.length))
        } else {
            guard NSMaxRange(range) < nsString.length else { return }
            let next = nsString.lineRange(for: NSRange(location: NSMaxRange(range), length: 0))
            var current = nsString.substring(with: range)
            var following = nsString.substring(with: next)
            if !following.hasSuffix("\n") { following += "\n"; current = String(current.dropLast()) }
            let combined = NSRange(location: range.location, length: range.length + next.length)
            replace(combined, with: following + current, select: NSRange(location: sel.location + (following as NSString).length, length: sel.length))
        }
    }

    func duplicateLines() {
        let range = selectedLinesRange()
        var text = nsString.substring(with: range)
        if !text.hasSuffix("\n") { text = "\n" + text }
        let sel = selectedRange()
        replace(NSRange(location: NSMaxRange(range), length: 0), with: text,
                select: NSRange(location: sel.location + (text as NSString).length, length: sel.length))
    }

    func deleteLines() {
        let range = selectedLinesRange()
        replace(range, with: "", select: NSRange(location: min(range.location, nsString.length - range.length), length: 0))
    }

    // MARK: Bracket matching

    private func updateBracketMatch() {
        guard let lm = layoutManager else { return }
        for r in bracketHighlight where NSMaxRange(r) <= nsString.length {
            lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: r)
        }
        bracketHighlight = []
        let sel = selectedRange()
        guard sel.length == 0, nsString.length < 2_000_000 else { return }
        let open: [unichar: unichar] = [40: 41, 91: 93, 123: 125]
        let close: [unichar: unichar] = [41: 40, 93: 91, 125: 123]
        var index = -1
        for candidate in [sel.location - 1, sel.location] where candidate >= 0 && candidate < nsString.length {
            let c = nsString.character(at: candidate)
            if open[c] != nil || close[c] != nil { index = candidate; break }
        }
        guard index >= 0 else { return }
        let c = nsString.character(at: index)
        var depth = 0
        var match = -1
        if let target = open[c] {
            var i = index
            while i < min(nsString.length, index + 20_000) {
                let ch = nsString.character(at: i)
                if ch == c { depth += 1 } else if ch == target { depth -= 1; if depth == 0 { match = i; break } }
                i += 1
            }
        } else if let target = close[c] {
            var i = index
            while i >= max(0, index - 20_000) {
                let ch = nsString.character(at: i)
                if ch == c { depth += 1 } else if ch == target { depth -= 1; if depth == 0 { match = i; break } }
                i -= 1
            }
        }
        guard match >= 0 else { return }
        let color = NSColor.controlAccentColor.withAlphaComponent(0.28)
        bracketHighlight = [NSRange(location: index, length: 1), NSRange(location: match, length: 1)]
        for r in bracketHighlight { lm.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: r) }
    }
}
