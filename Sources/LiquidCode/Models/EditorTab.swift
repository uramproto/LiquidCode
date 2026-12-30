import Foundation

enum TabContent {
    case code(CodeDocument)
    case image(URL)
    case media(URL)
    case pdf(URL)
    case binary(URL)
    case markdownPreview(CodeDocument)
    case diff(title: String, path: String, diff: String)
    case welcome
    case settings
    case extensionDetail(String)
}

@MainActor
final class EditorTab: ObservableObject, Identifiable {
    let id = UUID()
    let content: TabContent

    init(_ content: TabContent) {
        self.content = content
    }

    var url: URL? {
        switch content {
        case .code(let doc): doc.url
        case .image(let u), .media(let u), .pdf(let u), .binary(let u): u
        default: nil
        }
    }

    var document: CodeDocument? {
        if case .code(let doc) = content { return doc }
        return nil
    }

    var title: String {
        switch content {
        case .code(let doc): doc.url.lastPathComponent
        case .image(let u), .media(let u), .pdf(let u), .binary(let u): u.lastPathComponent
        case .markdownPreview(let doc): "Preview \(doc.url.lastPathComponent)"
        case .diff(let title, _, _): title
        case .welcome: "Welcome"
        case .settings: "Settings"
        case .extensionDetail(let id): "Extension: \(ExtensionManager.shared.info(for: id)?.name ?? id)"
        }
    }

    var icon: String {
        switch content {
        case .code(let doc): FileIcons.symbol(for: doc.url)
        case .image: "photo"
        case .media(let u): FileKind.of(u) == .audio ? "waveform" : "film"
        case .pdf: "doc.richtext"
        case .binary: "doc.zipper"
        case .markdownPreview: "eye"
        case .diff: "plusminus"
        case .welcome: "sparkles"
        case .settings: "gearshape"
        case .extensionDetail: "puzzlepiece.extension"
        }
    }

    /// Key used to avoid opening duplicate tabs for the same thing.
    var identity: String {
        switch content {
        case .code(let doc): "code:" + doc.url.path
        case .image(let u), .media(let u), .pdf(let u), .binary(let u): "file:" + u.path
        case .markdownPreview(let doc): "preview:" + doc.url.path
        case .diff(_, let path, _): "diff:" + path
        case .welcome: "welcome"
        case .settings: "settings"
        case .extensionDetail(let id): "ext:" + id
        }
    }
}

enum FileIcons {
    static func symbol(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "swift": "swift"
        case "md", "markdown": "text.document"
        case "json": "curlybraces"
        case "js", "jsx", "ts", "tsx", "mjs", "cjs": "chevron.left.forwardslash.chevron.right"
        case "html", "htm", "xml", "svg": "chevron.left.slash.chevron.right"
        case "css", "scss", "sass", "less": "paintbrush"
        case "py": "terminal"
        case "sh", "zsh", "bash", "fish": "apple.terminal"
        case "yml", "yaml", "toml", "ini", "plist": "slider.horizontal.3"
        case "png", "jpg", "jpeg", "gif", "heic", "webp": "photo"
        case "mp4", "mov", "m4v": "film"
        case "mp3", "wav", "m4a": "waveform"
        case "pdf": "doc.richtext"
        case "zip", "gz", "tar": "doc.zipper"
        case "c", "h", "cpp", "hpp", "cc", "m", "mm": "c.square"
        case "go": "g.square"
        case "rs": "r.square"
        case "java", "kt", "kts": "cup.and.saucer"
        case "astro": "sparkles"
        case "svelte", "vue": "chevron.left.forwardslash.chevron.right"
        case "cs": "number"
        case "lua", "dart", "zig": "curlybraces.square"
        case "rb": "diamond"
        case "sql": "cylinder"
        case "lock": "lock"
        default:
            switch url.lastPathComponent.lowercased() {
            case "dockerfile": "shippingbox"
            case "makefile": "hammer"
            case ".gitignore", ".gitattributes": "arrow.triangle.branch"
            case "license", "license.md": "checkmark.seal"
            default: "doc.text"
            }
        }
    }
}
