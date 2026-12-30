import AppKit

extension CodeTextView {
    static func severityColor(_ severity: Int) -> NSColor {
        switch severity {
        case 1: .systemRed
        case 2: .systemOrange
        default: .systemBlue
        }
    }

    /// Draws squiggles (as dotted underlines) for language-server diagnostics.
    func setDiagnostics(_ diagnostics: [Diagnostic]) {
        guard let lm = layoutManager else { return }
        let ns = string as NSString
        let full = NSRange(location: 0, length: ns.length)
        lm.removeTemporaryAttribute(.underlineStyle, forCharacterRange: full)
        lm.removeTemporaryAttribute(.underlineColor, forCharacterRange: full)

        let starts = LanguageServices.lineStarts(ns)
        func offset(_ line: Int, _ ch: Int) -> Int {
            guard line < starts.count else { return ns.length }
            let lineEnd = line + 1 < starts.count ? starts[line + 1] : ns.length
            return min(starts[line] + ch, lineEnd)
        }

        var ranges: [(range: NSRange, severity: Int, message: String)] = []
        var lines: [Int: Int] = [:]
        for d in diagnostics where d.severity <= 3 {
            let a = offset(d.line, d.character)
            var b = offset(d.endLine, d.endCharacter)
            if b <= a {
                // Zero-width: underline the word (or character) at that spot.
                let word = selectionRange(forProposedRange: NSRange(location: min(a, max(0, ns.length - 1)), length: 0), granularity: .selectByWord)
                b = word.length > 0 && NSMaxRange(word) <= ns.length ? NSMaxRange(word) : min(a + 1, ns.length)
            }
            let range = NSRange(location: a, length: max(0, b - a))
            ranges.append((range, d.severity, d.message))
            lines[d.line + 1] = min(lines[d.line + 1] ?? 9, d.severity)
            guard range.length > 0, NSMaxRange(range) <= ns.length else { continue }
            let style = NSUnderlineStyle.thick.rawValue | NSUnderlineStyle.patternDot.rawValue
            lm.addTemporaryAttribute(.underlineStyle, value: style, forCharacterRange: range)
            lm.addTemporaryAttribute(.underlineColor, value: Self.severityColor(d.severity), forCharacterRange: range)
        }
        diagnosticRanges = ranges
        diagnosticLines = lines
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    func diagnosticMessage(at index: Int) -> String? {
        let hits = diagnosticRanges.filter { NSLocationInRange(index, $0.range) || ($0.range.length == 0 && $0.range.location == index) }
        guard !hits.isEmpty else { return nil }
        return hits.sorted { $0.severity < $1.severity }
            .map { ($0.severity == 1 ? "Error: " : $0.severity == 2 ? "Warning: " : "") + $0.message }
            .joined(separator: "\n")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = diagnosticTracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        diagnosticTracking = t
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard !diagnosticRanges.isEmpty, let lm = layoutManager, let tc = textContainer else {
            if toolTip != nil { toolTip = nil }
            return
        }
        var point = convert(event.locationInWindow, from: nil)
        point.x -= textContainerOrigin.x
        point.y -= textContainerOrigin.y
        var fraction: CGFloat = 0
        let glyph = lm.glyphIndex(for: point, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        let glyphRect = lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc)
        let index = lm.characterIndexForGlyph(at: glyph)
        let message = glyphRect.insetBy(dx: -2, dy: -2).contains(point) ? diagnosticMessage(at: index) : nil
        if toolTip != message { toolTip = message }
    }
}
