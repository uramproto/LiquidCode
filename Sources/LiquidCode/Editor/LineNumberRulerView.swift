import AppKit

/// Transparent gutter that draws line numbers for the visible lines.
final class LineNumberRulerView: NSRulerView {
    private weak var textView: NSTextView?
    private var lineStarts: [Int] = [0]
    private var dirty = true

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 44
        NotificationCenter.default.addObserver(self, selector: #selector(textChanged), name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: NSTextView.didChangeSelectionNotification, object: textView)
    }

    required init(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }

    @objc private func textChanged() { dirty = true; needsDisplay = true }
    @objc private func redraw() { needsDisplay = true }

    func invalidate() { dirty = true; needsDisplay = true }

    private func rebuildLineStarts() {
        guard dirty, let s = textView?.string as NSString? else { return }
        dirty = false
        var starts = [0]
        starts.reserveCapacity(s.length / 30)
        var i = 0
        let len = s.length
        let buffer = UnsafeMutablePointer<unichar>.allocate(capacity: 4096)
        defer { buffer.deallocate() }
        while i < len {
            let n = min(4096, len - i)
            s.getCharacters(buffer, range: NSRange(location: i, length: n))
            for j in 0..<n where buffer[j] == 10 { starts.append(i + j + 1) }
            i += n
        }
        lineStarts = starts
        let digits = max(3, String(starts.count).count)
        let font = labelFont
        let width = CGFloat(digits) * ("8" as NSString).size(withAttributes: [.font: font]).width + 22
        if abs(width - ruleThickness) > 1 { ruleThickness = width }
    }

    private func lineNumber(forCharacter index: Int) -> Int {
        var lo = 0, hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts[mid] <= index { lo = mid } else { hi = mid - 1 }
        }
        return lo + 1
    }

    private var labelFont: NSFont {
        let size = max(9, (textView?.font?.pointSize ?? 13) - 1)
        return NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawHashMarksAndLabels(in: dirtyRect)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        rebuildLineStarts()
        let s = tv.string as NSString
        let visible = tv.visibleRect
        let glyphRange = lm.glyphRange(forBoundingRect: visible, in: tc)
        let charRange = lm.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let font = labelFont
        let selectionLine = lineNumber(forCharacter: min(tv.selectedRange().location, s.length))
        let normal: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.6)]
        let current: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
        let yOffset = convert(NSPoint.zero, from: tv).y + tv.textContainerOrigin.y

        var line = lineNumber(forCharacter: charRange.location)
        var index = lineStarts[line - 1]
        while index <= NSMaxRange(charRange) && line <= lineStarts.count {
            if index >= s.length && !(index == s.length && (s.length == 0 || s.character(at: s.length - 1) == 10)) { break }
            var fragmentRect: NSRect
            if index >= s.length {
                fragmentRect = lm.extraLineFragmentRect
            } else {
                let glyph = lm.glyphIndexForCharacter(at: index)
                fragmentRect = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
            let label = "\(line)" as NSString
            let attrs = line == selectionLine ? current : normal
            let size = label.size(withAttributes: attrs)
            let lineHeight = fragmentRect.height
            let y = fragmentRect.minY + yOffset + (lineHeight - size.height) / 2
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: y), withAttributes: attrs)
            if let severity = (tv as? CodeTextView)?.diagnosticLines[line] {
                let d: CGFloat = 6
                let dot = NSRect(x: 4, y: fragmentRect.minY + yOffset + (lineHeight - d) / 2, width: d, height: d)
                CodeTextView.severityColor(severity).setFill()
                NSBezierPath(ovalIn: dot).fill()
            }
            line += 1
            guard line - 1 < lineStarts.count else { break }
            index = lineStarts[line - 1]
        }
    }
}
