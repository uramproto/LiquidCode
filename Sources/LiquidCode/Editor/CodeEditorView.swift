import SwiftUI
import AppKit

/// Holds the AppKit editor for a document so switching tabs keeps undo
/// history, scroll position and selection.
@MainActor
final class EditorHost {
    let scrollView: NSScrollView
    let textView: CodeTextView
    let ruler: LineNumberRulerView
    let coordinator: CodeEditorCoordinator

    init(document: CodeDocument) {
        let storage = NSTextStorage(string: document.text)
        let layout = NSLayoutManager()
        layout.allowsNonContiguousLayout = true
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)

        let tv = CodeTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), textContainer: container)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.textColor = .labelColor
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.insertionPointColor = .controlAccentColor
        tv.textContainerInset = NSSize(width: 6, height: 10)
        tv.isVerticallyResizable = true
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.autoresizingMask = [.width]
        tv.selectedTextAttributes = [.backgroundColor: NSColor.controlAccentColor.withAlphaComponent(0.3)]
        tv.language = document.language

        let sv = NSScrollView()
        sv.drawsBackground = false
        sv.backgroundColor = .clear
        sv.hasVerticalScroller = true
        sv.autohidesScrollers = true
        sv.scrollerStyle = .overlay
        sv.documentView = tv
        sv.contentView.drawsBackground = false

        let ruler = LineNumberRulerView(textView: tv)
        sv.verticalRulerView = ruler
        sv.hasVerticalRuler = true

        scrollView = sv
        textView = tv
        self.ruler = ruler
        coordinator = CodeEditorCoordinator(document: document)
        tv.delegate = coordinator
        coordinator.textView = tv
        tv.onTextChange = { [weak document] text in document?.textDidChange(text) }
        document.textView = tv
        apply(settings: AppSettings.shared)
        coordinator.rehighlight(immediate: true)
        let url = document.url
        DispatchQueue.main.async { tv.setDiagnostics(LanguageServices.shared.diagnostics(for: url)) }
    }

    func apply(settings: AppSettings) {
        let tv = textView
        let font = settings.editorFont
        if tv.font != font {
            tv.font = font
            tv.typingAttributes[.font] = font
            let para = NSMutableParagraphStyle()
            para.lineHeightMultiple = 1.18
            para.defaultTabInterval = CGFloat(settings.tabSize) * (" " as NSString).size(withAttributes: [.font: font]).width
            para.tabStops = []
            tv.defaultParagraphStyle = para
            tv.typingAttributes[.paragraphStyle] = para
            tv.typingAttributes[.foregroundColor] = NSColor.labelColor
            tv.textStorage?.addAttributes([.font: font, .paragraphStyle: para, .foregroundColor: NSColor.labelColor], range: NSRange(location: 0, length: tv.textStorage?.length ?? 0))
            ruler.invalidate()
        }
        tv.indentUnit = settings.indentUnit
        tv.autoClosePairs = settings.autoClosePairs
        tv.highlightCurrentLine = settings.highlightCurrentLine
        scrollView.rulersVisible = settings.showLineNumbers

        let wrap = settings.wordWrap
        if let tc = tv.textContainer, tc.widthTracksTextView != wrap {
            tc.widthTracksTextView = wrap
            tv.isHorizontallyResizable = !wrap
            scrollView.hasHorizontalScroller = !wrap
            if wrap {
                tc.containerSize = NSSize(width: scrollView.contentSize.width, height: .greatestFiniteMagnitude)
                tv.frame.size.width = scrollView.contentSize.width
            } else {
                tc.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            }
        } else if !wrap {
            tv.isHorizontallyResizable = true
            scrollView.hasHorizontalScroller = true
        }
        tv.needsDisplay = true
    }
}

@MainActor
final class CodeEditorCoordinator: NSObject, NSTextViewDelegate {
    weak var document: CodeDocument?
    weak var textView: CodeTextView?
    private var highlightWork: DispatchWorkItem?
    var styleKey = ""

    init(document: CodeDocument) {
        self.document = document
    }

    func rehighlight(immediate: Bool = false) {
        highlightWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let tv = self.textView, let doc = self.document else { return }
            tv.language = doc.language
            let length = (tv.string as NSString).length
            if length > 400_000, let lm = tv.layoutManager, let tc = tv.textContainer {
                // Large files: only colour what's on screen (plus margin).
                let glyphs = lm.glyphRange(forBoundingRect: tv.visibleRect.insetBy(dx: 0, dy: -2000), in: tc)
                let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
                SyntaxHighlighter.highlight(tv, language: doc.language, theme: SyntaxTheme.current, range: chars)
            } else {
                SyntaxHighlighter.highlight(tv, language: doc.language, theme: SyntaxTheme.current)
            }
        }
        highlightWork = work
        if immediate { work.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work) }
    }

    func textDidChange(_ notification: Notification) {
        guard let tv = textView else { return }
        tv.onTextChange?(tv.string)
        rehighlight()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let tv = textView, let doc = document else { return }
        let sel = tv.selectedRange()
        let ns = tv.string as NSString
        let loc = min(sel.location, ns.length)
        // Line/column computed from the start (fast enough with a single pass over NSString).
        var line = 1
        var lastLineStart = 0
        var i = 0
        let buffer = UnsafeMutablePointer<unichar>.allocate(capacity: 4096)
        defer { buffer.deallocate() }
        while i < loc {
            let n = min(4096, loc - i)
            ns.getCharacters(buffer, range: NSRange(location: i, length: n))
            for j in 0..<n where buffer[j] == 10 { line += 1; lastLineStart = i + j + 1 }
            i += n
        }
        let column = loc - lastLineStart + 1
        let length = sel.length
        DispatchQueue.main.async {
            if doc.cursorLine != line { doc.cursorLine = line }
            if doc.cursorColumn != column { doc.cursorColumn = column }
            if doc.selectionLength != length { doc.selectionLength = length }
        }
    }
}

struct CodeEditorView: NSViewRepresentable {
    let document: CodeDocument
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var extensions: ExtensionManager
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let host = EditorHostCache.host(for: document)
        if host.scrollView.superview !== nsView {
            nsView.subviews.forEach { $0.removeFromSuperview() }
            attach(to: nsView)
        }
        host.apply(settings: settings)
        let key = "\(settings.syntaxTheme)|\(colorScheme)|\(extensions.installed.count)|\(document.language.id)"
        if host.coordinator.styleKey != key {
            host.coordinator.styleKey = key
            host.coordinator.rehighlight(immediate: true)
        }
    }

    private func attach(to container: NSView) {
        let host = EditorHostCache.host(for: document)
        let sv = host.scrollView
        sv.removeFromSuperview()
        sv.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(sv)
        NSLayoutConstraint.activate([
            sv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            sv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            sv.topAnchor.constraint(equalTo: container.topAnchor),
            sv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        DispatchQueue.main.async {
            host.textView.window?.makeFirstResponder(host.textView)
        }
    }
}

@MainActor
enum EditorHostCache {
    private static var hosts: [ObjectIdentifier: EditorHost] = [:]

    static func host(for document: CodeDocument) -> EditorHost {
        let key = ObjectIdentifier(document)
        if let h = hosts[key] { return h }
        let h = EditorHost(document: document)
        hosts[key] = h
        return h
    }

    static func existingHost(for document: CodeDocument) -> EditorHost? {
        hosts[ObjectIdentifier(document)]
    }

    static func prune(keeping documents: [CodeDocument]) {
        let live = Set(documents.map(ObjectIdentifier.init))
        hosts = hosts.filter { live.contains($0.key) }
    }

    static func rehighlightAll() {
        hosts.values.forEach { $0.coordinator.rehighlight(immediate: true) }
    }
}
