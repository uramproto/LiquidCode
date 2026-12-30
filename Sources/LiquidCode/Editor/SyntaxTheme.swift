import AppKit

struct SyntaxTheme: Identifiable {
    let id: String
    let requiresExtension: Bool
    let dark: [TokenKind: NSColor]
    let light: [TokenKind: NSColor]

    func color(_ kind: TokenKind) -> NSColor {
        let d = dark[kind] ?? .labelColor
        let l = light[kind] ?? .labelColor
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? d : l
        }
    }

    private static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }

    static let liquid = SyntaxTheme(
        id: "Liquid", requiresExtension: false,
        dark: [.keyword: hex(0xFF7AB6), .type: hex(0x7DD3FC), .string: hex(0xFFB38A), .number: hex(0xD8B4FE),
               .comment: hex(0x8B95A7), .function: hex(0x93E5C8), .attribute: hex(0xFDD663), .preprocessor: hex(0xFDBA74),
               .tag: hex(0x7DD3FC), .property: hex(0xA5B4FC), .constant: hex(0xD8B4FE), .heading: hex(0x7DD3FC),
               .link: hex(0x93C5FD), .regex: hex(0xFCA5A5)],
        light: [.keyword: hex(0xB4246E), .type: hex(0x0E6E9C), .string: hex(0xB4501C), .number: hex(0x6D28D9),
                .comment: hex(0x6B7280), .function: hex(0x047857), .attribute: hex(0x9A6700), .preprocessor: hex(0xC2410C),
                .tag: hex(0x0E6E9C), .property: hex(0x4338CA), .constant: hex(0x6D28D9), .heading: hex(0x0E6E9C),
                .link: hex(0x1D4ED8), .regex: hex(0xB91C1C)])

    static let aurora = SyntaxTheme(
        id: "Aurora", requiresExtension: true,
        dark: [.keyword: hex(0xC792EA), .type: hex(0xFFCB6B), .string: hex(0xC3E88D), .number: hex(0xF78C6C),
               .comment: hex(0x697098), .function: hex(0x82AAFF), .attribute: hex(0x89DDFF), .preprocessor: hex(0xF07178),
               .tag: hex(0xF07178), .property: hex(0x89DDFF), .constant: hex(0xF78C6C), .heading: hex(0x82AAFF),
               .link: hex(0x89DDFF), .regex: hex(0xF07178)],
        light: [.keyword: hex(0x7C3AED), .type: hex(0xB45309), .string: hex(0x4D7C0F), .number: hex(0xC2410C),
                .comment: hex(0x7C819A), .function: hex(0x1D4ED8), .attribute: hex(0x0369A1), .preprocessor: hex(0xBE123C),
                .tag: hex(0xBE123C), .property: hex(0x0369A1), .constant: hex(0xC2410C), .heading: hex(0x1D4ED8),
                .link: hex(0x0369A1), .regex: hex(0xBE123C)])

    static let solar = SyntaxTheme(
        id: "Solar Flare", requiresExtension: true,
        dark: [.keyword: hex(0xFF9E64), .type: hex(0xFFD580), .string: hex(0xE6DB74), .number: hex(0xFF6E6E),
               .comment: hex(0x9A8F7A), .function: hex(0xFFB86C), .attribute: hex(0xF4A261), .preprocessor: hex(0xE76F51),
               .tag: hex(0xFF9E64), .property: hex(0xFFD580), .constant: hex(0xFF6E6E), .heading: hex(0xFFB86C),
               .link: hex(0xF4A261), .regex: hex(0xE76F51)],
        light: [.keyword: hex(0xC2410C), .type: hex(0x92400E), .string: hex(0x6B7A00), .number: hex(0xB91C1C),
                .comment: hex(0x8A7F6A), .function: hex(0xB45309), .attribute: hex(0x9A3412), .preprocessor: hex(0x9F1239),
                .tag: hex(0xC2410C), .property: hex(0x92400E), .constant: hex(0xB91C1C), .heading: hex(0xB45309),
                .link: hex(0x9A3412), .regex: hex(0x9F1239)])

    static let mono = SyntaxTheme(
        id: "Frosted Mono", requiresExtension: true,
        dark: [.keyword: hex(0xFFFFFF), .type: hex(0xD4D4D8), .string: hex(0xA1A1AA), .number: hex(0xE4E4E7),
               .comment: hex(0x71717A), .function: hex(0xF4F4F5), .attribute: hex(0xD4D4D8), .preprocessor: hex(0xA1A1AA),
               .tag: hex(0xE4E4E7), .property: hex(0xD4D4D8), .constant: hex(0xE4E4E7), .heading: hex(0xFFFFFF),
               .link: hex(0xD4D4D8), .regex: hex(0xA1A1AA)],
        light: [.keyword: hex(0x000000), .type: hex(0x27272A), .string: hex(0x52525B), .number: hex(0x18181B),
                .comment: hex(0x8E8E96), .function: hex(0x09090B), .attribute: hex(0x3F3F46), .preprocessor: hex(0x52525B),
                .tag: hex(0x18181B), .property: hex(0x3F3F46), .constant: hex(0x18181B), .heading: hex(0x000000),
                .link: hex(0x3F3F46), .regex: hex(0x52525B)])

    static let all: [SyntaxTheme] = [liquid, aurora, solar, mono]

    @MainActor
    static var current: SyntaxTheme {
        let id = AppSettings.shared.syntaxTheme
        let theme = all.first { $0.id == id } ?? liquid
        if theme.requiresExtension && !ExtensionManager.shared.isInstalled(ExtensionManager.themesID) { return liquid }
        return theme
    }
}

/// Applies token colors as layout-manager temporary attributes, so highlighting
/// never touches the text storage (no undo noise, no re-entrant edits).
enum SyntaxHighlighter {
    @MainActor
    static func highlight(_ textView: NSTextView, language: Language, theme: SyntaxTheme, range requested: NSRange? = nil) {
        guard let lm = textView.layoutManager else { return }
        let ns = textView.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        let range = requested.map { NSIntersectionRange($0, full) } ?? full
        guard range.length > 0 || full.length == 0 else { return }
        lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        guard language.id != Language.plainText.id else { return }
        let compiled = language.compiled
        let string = textView.string
        for (regex, kind, group) in compiled.rules {
            let color = theme.color(kind)
            regex.enumerateMatches(in: string, range: range) { m, _, _ in
                guard let m else { return }
                let r = m.range(at: group)
                if r.location != NSNotFound { lm.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: r) }
            }
        }
        if let sc = compiled.stringsAndComments {
            let colors = compiled.scKinds.map(theme.color)
            sc.enumerateMatches(in: string, range: range) { m, _, _ in
                guard let m else { return }
                for g in 1..<m.numberOfRanges {
                    let r = m.range(at: g)
                    if r.location != NSNotFound {
                        lm.addTemporaryAttribute(.foregroundColor, value: colors[g - 1], forCharacterRange: r)
                        break
                    }
                }
            }
        }
        for (regex, kind) in compiled.postRules {
            let color = theme.color(kind)
            regex.enumerateMatches(in: string, range: range) { m, _, _ in
                if let r = m?.range { lm.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: r) }
            }
        }
    }
}
