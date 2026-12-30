import Foundation

enum TokenKind: String, CaseIterable {
    case plain, keyword, type, string, number, comment, function, attribute, preprocessor, tag, property, constant, heading, link, regex
}

/// A regex-driven grammar. Strings and comments are matched by a single
/// alternation so whichever starts first wins (e.g. "http://" in a string).
struct Language: Equatable, Identifiable {
    let id: String
    let name: String
    var extensions: [String] = []
    var fileNames: [String] = []
    var lineComment: String? = nil
    var blockComment: (String, String)? = nil
    var keywords: [String] = []
    var types: [String] = []
    var constants: [String] = []
    var stringPatterns: [String] = [#""(?:\\.|[^"\\\n])*""#]
    var extraRules: [(String, TokenKind)] = []
    var capitalizedAreTypes = true
    var functionCalls = true
    var indentAfter: Set<Character> = ["{", "[", "("]
    /// Rules applied after strings/comments (e.g. JSON object keys).
    var postRules: [(String, TokenKind)] = []

    static func == (a: Language, b: Language) -> Bool { a.id == b.id }

    // MARK: Compiled rules (cached per language id)

    struct Compiled {
        let rules: [(NSRegularExpression, TokenKind, Int)] // regex, kind, capture group
        let stringsAndComments: NSRegularExpression?
        let scKinds: [TokenKind] // kind per capture group in stringsAndComments
        let postRules: [(NSRegularExpression, TokenKind)]
    }

    nonisolated(unsafe) private static var cache: [String: Compiled] = [:]
    private static let cacheLock = NSLock()

    var compiled: Compiled {
        Language.cacheLock.lock()
        defer { Language.cacheLock.unlock() }
        if let c = Language.cache[id] { return c }
        let c = compile()
        Language.cache[id] = c
        return c
    }

    private func compile() -> Compiled {
        var rules: [(NSRegularExpression, TokenKind, Int)] = []
        func add(_ pattern: String, _ kind: TokenKind, group: Int = 0, options: NSRegularExpression.Options = []) {
            if let r = try? NSRegularExpression(pattern: pattern, options: options) { rules.append((r, kind, group)) }
        }
        if functionCalls { add(#"\b([A-Za-z_][A-Za-z0-9_]*)\s*(?=\()"#, .function, group: 1) }
        if capitalizedAreTypes { add(#"\b[A-Z][A-Za-z0-9_]*\b"#, .type) }
        add(#"\b(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)\b"#, .number)
        if !types.isEmpty { add("\\b(?:" + types.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")\\b", .type) }
        if !constants.isEmpty { add("\\b(?:" + constants.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")\\b", .constant) }
        if !keywords.isEmpty { add("(?<![\\w.$])(?:" + keywords.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")(?![\\w$])", .keyword) }
        for (p, k) in extraRules { add(p, k, options: [.anchorsMatchLines]) }

        var parts: [String] = []
        var kinds: [TokenKind] = []
        if let (open, close) = blockComment {
            parts.append("(" + NSRegularExpression.escapedPattern(for: open) + "[\\s\\S]*?(?:" + NSRegularExpression.escapedPattern(for: close) + "|\\z))")
            kinds.append(.comment)
        }
        if let lc = lineComment {
            let guardPrefix = lc == "#" ? "(?<![\\w$])" : ""
            parts.append("(" + guardPrefix + NSRegularExpression.escapedPattern(for: lc) + "[^\\n]*)")
            kinds.append(.comment)
        }
        for s in stringPatterns {
            parts.append("(" + s + ")")
            kinds.append(.string)
        }
        let sc = parts.isEmpty ? nil : try? NSRegularExpression(pattern: parts.joined(separator: "|"), options: [.anchorsMatchLines])
        let post = postRules.compactMap { p, k in (try? NSRegularExpression(pattern: p, options: [.anchorsMatchLines])).map { ($0, k) } }
        return Compiled(rules: rules, stringsAndComments: sc, scKinds: kinds, postRules: post)
    }

    // MARK: Detection

    static func detect(url: URL) -> Language {
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent.lowercased()
        return all.first { $0.fileNames.contains(name) } ?? all.first { $0.extensions.contains(ext) } ?? .plainText
    }

    static func byID(_ id: String) -> Language { all.first { $0.id == id } ?? .plainText }

    // MARK: Definitions

    static let cStrings = [#""(?:\\.|[^"\\\n])*""#, #"'(?:\\.|[^'\\\n])*'"#]

    static let plainText = Language(id: "plaintext", name: "Plain Text", lineComment: nil, stringPatterns: [], capitalizedAreTypes: false, functionCalls: false)

    static let swift = Language(
        id: "swift", name: "Swift", extensions: ["swift"], fileNames: [],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init", "inout", "internal", "let", "open", "operator", "private", "precedencegroup", "protocol", "public", "rethrows", "static", "struct", "subscript", "typealias", "var", "break", "case", "catch", "continue", "default", "defer", "do", "else", "fallthrough", "for", "guard", "if", "in", "repeat", "return", "throw", "switch", "where", "while", "as", "is", "super", "self", "Self", "throws", "try", "await", "async", "actor", "some", "any", "convenience", "dynamic", "final", "lazy", "mutating", "nonmutating", "optional", "override", "required", "weak", "unowned", "indirect", "isolated", "nonisolated", "consuming", "borrowing", "package", "macro", "get", "set", "willSet", "didSet", "sending"],
        constants: ["true", "false", "nil"],
        stringPatterns: [#""""[\s\S]*?(?:"""|\z)"#, ##"#?"(?:\\.|[^"\\\n])*"#?"##],
        extraRules: [(#"@[A-Za-z_]\w*"#, .attribute), (#"#(?:if|elseif|else|endif|available|selector|keyPath|warning|error|Preview|file|line|function|unavailable)\b"#, .preprocessor)]
    )

    static let javascript = Language(
        id: "javascript", name: "JavaScript", extensions: ["js", "jsx", "mjs", "cjs"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["async", "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do", "else", "export", "extends", "finally", "for", "from", "function", "get", "if", "import", "in", "instanceof", "let", "new", "of", "return", "set", "static", "super", "switch", "this", "throw", "try", "typeof", "var", "void", "while", "with", "yield", "as"],
        constants: ["true", "false", "null", "undefined", "NaN", "Infinity"],
        stringPatterns: cStrings + [#"`(?:\\.|[^`\\])*`"#],
        extraRules: [(#"@[A-Za-z_]\w*"#, .attribute)]
    )

    static let typescript = Language(id: "typescript", name: "TypeScript", extensions: ["ts", "tsx", "mts", "cts"],
                     lineComment: "//", blockComment: ("/*", "*/"),
                     keywords: javascript.keywords + ["interface", "type", "enum", "implements", "namespace", "declare", "abstract", "private", "protected", "public", "readonly", "keyof", "infer", "is", "satisfies", "module", "override"],
                     types: ["string", "number", "boolean", "any", "unknown", "never", "void", "object", "bigint", "symbol"],
                     constants: javascript.constants, stringPatterns: javascript.stringPatterns, extraRules: javascript.extraRules)

    static let python = Language(
        id: "python", name: "Python", extensions: ["py", "pyw", "pyi"],
        lineComment: "#",
        keywords: ["and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise", "return", "try", "while", "with", "yield", "match", "case", "self", "cls"],
        types: ["int", "float", "str", "bool", "list", "dict", "set", "tuple", "bytes", "object", "type"],
        constants: ["True", "False", "None"],
        stringPatterns: [#"[rbfuRBFU]{0,2}"""[\s\S]*?(?:"""|\z)"#, #"[rbfuRBFU]{0,2}'''[\s\S]*?(?:'''|\z)"#, #"[rbfuRBFU]{0,2}"(?:\\.|[^"\\\n])*""#, #"[rbfuRBFU]{0,2}'(?:\\.|[^'\\\n])*'"#],
        extraRules: [(#"^\s*@[\w.]+"#, .attribute)],
        indentAfter: ["{", "[", "(", ":"]
    )

    static let json = Language(
        id: "json", name: "JSON", extensions: ["json", "jsonc", "json5", "geojson", "webmanifest"], fileNames: [".prettierrc", ".eslintrc", "package.resolved"],
        lineComment: "//", blockComment: ("/*", "*/"),
        constants: ["true", "false", "null"],
        stringPatterns: [#""(?:\\.|[^"\\\n])*""#],
        extraRules: [], capitalizedAreTypes: false, functionCalls: false,
        postRules: [(#""(?:\\.|[^"\\\n])*"(?=\s*:)"#, .property)]
    )

    static let html = Language(
        id: "html", name: "HTML", extensions: ["html", "htm", "xhtml"],
        blockComment: ("<!--", "-->"),
        stringPatterns: [#""[^"]*""#, #"'[^']*'"#],
        extraRules: [(#"</?[A-Za-z][\w:.-]*"#, .tag), (#"/?>"#, .tag), (#"\s[A-Za-z_:@][\w:.-]*(?==)"#, .property), (#"&\w+;"#, .constant), (#"<!DOCTYPE[^>]*>"#, .preprocessor)],
        capitalizedAreTypes: false, functionCalls: false
    )

    static let xml = Language(
        id: "xml", name: "XML", extensions: ["xml", "plist", "svg", "xib", "storyboard", "csproj", "xaml", "entitlements"],
        blockComment: ("<!--", "-->"),
        stringPatterns: [#""[^"]*""#, #"'[^']*'"#],
        extraRules: [(#"</?[A-Za-z][\w:.-]*"#, .tag), (#"/?>"#, .tag), (#"\s[A-Za-z_:][\w:.-]*(?==)"#, .property), (#"<\?[^?]*\?>"#, .preprocessor)],
        capitalizedAreTypes: false, functionCalls: false
    )

    static let css = Language(
        id: "css", name: "CSS", extensions: ["css", "scss", "sass", "less"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["!important", "@media", "@import", "@keyframes", "@font-face", "@supports", "@mixin", "@include", "@extend", "@use", "@layer"],
        stringPatterns: cStrings,
        extraRules: [(#"[\w-]+(?=\s*:[^:])"#, .property), (#"#[0-9a-fA-F]{3,8}\b"#, .number), (#"\b\d+(?:\.\d+)?(?:px|em|rem|%|vh|vw|s|ms|deg|fr)\b"#, .number), (#"[.#][A-Za-z_][\w-]*(?=[^;{}]*\{)"#, .type), (#"\$[\w-]+|--[\w-]+"#, .attribute)],
        capitalizedAreTypes: false
    )

    static let markdown = Language(
        id: "markdown", name: "Markdown", extensions: ["md", "markdown", "mdx"],
        stringPatterns: [#"```[\s\S]*?(?:```|\z)"#, #"`[^`\n]+`"#],
        extraRules: [(#"^#{1,6}\s.*$"#, .heading), (#"\*\*[^*\n]+\*\*|__[^_\n]+__"#, .keyword), (#"(?<![*\w])\*[^*\n]+\*(?!\*)|(?<![_\w])_[^_\n]+_(?!_)"#, .attribute), (#"!?\[[^\]\n]*\]\([^)\n]*\)"#, .link), (#"^\s*(?:[-*+]|\d+\.)\s"#, .constant), (#"^>.*$"#, .comment)],
        capitalizedAreTypes: false, functionCalls: false
    )

    static let shell = Language(
        id: "shell", name: "Shell Script", extensions: ["sh", "bash", "zsh", "fish", "command"], fileNames: [".zshrc", ".bashrc", ".bash_profile", ".zprofile", ".profile", ".env", ".envrc"],
        lineComment: "#",
        keywords: ["if", "then", "else", "elif", "fi", "case", "esac", "for", "while", "until", "do", "done", "in", "function", "return", "exit", "local", "export", "readonly", "source", "alias", "unset", "shift", "set", "echo", "cd", "eval", "exec", "trap"],
        stringPatterns: [#""(?:\\.|[^"\\])*""#, #"'[^']*'"#],
        extraRules: [(#"\$\{?[A-Za-z_][\w]*\}?|\$[0-9@#?*$!-]"#, .attribute), (#"^#!.*$"#, .preprocessor)],
        capitalizedAreTypes: false, functionCalls: false
    )

    static let yaml = Language(
        id: "yaml", name: "YAML", extensions: ["yml", "yaml"],
        lineComment: "#",
        constants: ["true", "false", "null", "yes", "no", "on", "off"],
        stringPatterns: [#""(?:\\.|[^"\\\n])*""#, #"'[^'\n]*'"#],
        extraRules: [(#"^\s*-?\s*[\w./-]+(?=\s*:)"#, .property), (#"^---$|^\.\.\.$"#, .preprocessor), (#"[&*][\w-]+"#, .attribute)],
        capitalizedAreTypes: false, functionCalls: false, indentAfter: [":"]
    )

    static let toml = Language(
        id: "toml", name: "TOML", extensions: ["toml", "ini", "cfg", "conf", "properties"], fileNames: [".editorconfig", ".gitconfig"],
        lineComment: "#",
        constants: ["true", "false"],
        stringPatterns: [#""""[\s\S]*?(?:"""|\z)"#, #""(?:\\.|[^"\\\n])*""#, #"'[^'\n]*'"#],
        extraRules: [(#"^\s*\[\[?[^\]\n]+\]\]?"#, .heading), (#"^\s*[\w.-]+(?=\s*=)"#, .property)],
        capitalizedAreTypes: false, functionCalls: false
    )

    static let c = Language(
        id: "c", name: "C / C++ / Objective-C", extensions: ["c", "h", "cpp", "hpp", "cc", "cxx", "hh", "m", "mm", "ino", "metal"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["auto", "break", "case", "char", "const", "continue", "default", "do", "double", "else", "enum", "extern", "float", "for", "goto", "if", "inline", "int", "long", "register", "return", "short", "signed", "sizeof", "static", "struct", "switch", "typedef", "union", "unsigned", "void", "volatile", "while", "class", "namespace", "template", "typename", "public", "private", "protected", "virtual", "override", "new", "delete", "this", "using", "try", "catch", "throw", "constexpr", "noexcept", "operator", "friend", "explicit", "mutable", "bool", "self", "super", "id", "instancetype", "@interface", "@implementation", "@end", "@property", "@protocol", "@class", "co_await", "co_return", "decltype", "static_cast", "dynamic_cast", "reinterpret_cast", "const_cast", "concept", "requires"],
        types: ["size_t", "uint8_t", "uint16_t", "uint32_t", "uint64_t", "int8_t", "int16_t", "int32_t", "int64_t", "std", "string", "vector"],
        constants: ["true", "false", "NULL", "nullptr", "nil", "YES", "NO"],
        stringPatterns: [#"@?"(?:\\.|[^"\\\n])*""#, #"'(?:\\.|[^'\\\n])*'"#],
        extraRules: [(#"^\s*#\s*\w+.*$"#, .preprocessor)]
    )

    static let go = Language(
        id: "go", name: "Go", extensions: ["go"], fileNames: ["go.mod", "go.sum"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough", "for", "func", "go", "goto", "if", "import", "interface", "map", "package", "range", "return", "select", "struct", "switch", "type", "var"],
        types: ["bool", "byte", "complex64", "complex128", "error", "float32", "float64", "int", "int8", "int16", "int32", "int64", "rune", "string", "uint", "uint8", "uint16", "uint32", "uint64", "uintptr", "any"],
        constants: ["true", "false", "nil", "iota"],
        stringPatterns: [#""(?:\\.|[^"\\\n])*""#, #"`[^`]*`"#, #"'(?:\\.|[^'\\\n])*'"#]
    )

    static let rust = Language(
        id: "rust", name: "Rust", extensions: ["rs"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum", "extern", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return", "self", "Self", "static", "struct", "super", "trait", "type", "unsafe", "use", "where", "while", "yield"],
        types: ["i8", "i16", "i32", "i64", "i128", "isize", "u8", "u16", "u32", "u64", "u128", "usize", "f32", "f64", "bool", "char", "str"],
        constants: ["true", "false", "None", "Some", "Ok", "Err"],
        stringPatterns: [##"r#*"[\s\S]*?"#*"##, #""(?:\\.|[^"\\])*""#],
        extraRules: [(#"#!?\[[^\]]*\]"#, .attribute), (#"\b[a-z_]\w*!"#, .preprocessor), (#"'[a-z_]\w*\b(?!')"#, .attribute)]
    )

    static let java = Language(
        id: "java", name: "Java", extensions: ["java", "scala", "groovy", "gradle"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["abstract", "assert", "boolean", "break", "byte", "case", "catch", "char", "class", "const", "continue", "default", "do", "double", "else", "enum", "extends", "final", "finally", "float", "for", "if", "implements", "import", "instanceof", "int", "interface", "long", "native", "new", "package", "private", "protected", "public", "return", "short", "static", "super", "switch", "synchronized", "this", "throw", "throws", "transient", "try", "void", "volatile", "while", "var", "val", "fun", "object", "companion", "data", "sealed", "when", "is", "in", "out", "override", "open", "internal", "lateinit", "suspend", "inline", "record", "yield", "typealias"],
        constants: ["true", "false", "null"],
        stringPatterns: [#""""[\s\S]*?(?:"""|\z)"#, #""(?:\\.|[^"\\\n])*""#, #"'(?:\\.|[^'\\\n])*'"#],
        extraRules: [(#"@[A-Za-z_]\w*"#, .attribute)]
    )

    static let ruby = Language(
        id: "ruby", name: "Ruby", extensions: ["rb", "rake", "gemspec"], fileNames: ["gemfile", "rakefile", "podfile", "fastfile", "brewfile"],
        lineComment: "#",
        keywords: ["alias", "and", "begin", "break", "case", "class", "def", "defined?", "do", "else", "elsif", "end", "ensure", "for", "if", "in", "module", "next", "not", "or", "redo", "rescue", "retry", "return", "self", "super", "then", "undef", "unless", "until", "when", "while", "yield", "require", "include", "extend", "attr_accessor", "attr_reader", "attr_writer", "private", "protected", "public", "lambda", "proc"],
        constants: ["true", "false", "nil"],
        stringPatterns: [#""(?:\\.|[^"\\])*""#, #"'(?:\\.|[^'\\])*'"#],
        extraRules: [(#":[A-Za-z_]\w*[?!]?"#, .constant), (#"@{1,2}[A-Za-z_]\w*"#, .attribute)]
    )

    static let php = Language(
        id: "php", name: "PHP", extensions: ["php", "phtml"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["abstract", "and", "array", "as", "break", "callable", "case", "catch", "class", "clone", "const", "continue", "declare", "default", "do", "echo", "else", "elseif", "empty", "enddeclare", "endfor", "endforeach", "endif", "endswitch", "endwhile", "extends", "final", "finally", "fn", "for", "foreach", "function", "global", "goto", "if", "implements", "include", "include_once", "instanceof", "insteadof", "interface", "isset", "list", "match", "namespace", "new", "or", "print", "private", "protected", "public", "readonly", "require", "require_once", "return", "static", "switch", "throw", "trait", "try", "unset", "use", "var", "while", "xor", "yield"],
        constants: ["true", "false", "null", "TRUE", "FALSE", "NULL"],
        stringPatterns: cStrings,
        extraRules: [(#"\$[A-Za-z_]\w*"#, .attribute), (#"<\?php|\?>"#, .preprocessor)]
    )

    static let sql = Language(
        id: "sql", name: "SQL", extensions: ["sql", "psql", "sqlite"],
        lineComment: "--", blockComment: ("/*", "*/"),
        keywords: ["select", "from", "where", "insert", "into", "values", "update", "set", "delete", "create", "table", "drop", "alter", "add", "column", "index", "primary", "key", "foreign", "references", "join", "left", "right", "inner", "outer", "full", "on", "and", "or", "not", "null", "is", "in", "like", "between", "group", "by", "order", "having", "limit", "offset", "as", "distinct", "union", "all", "exists", "case", "when", "then", "else", "end", "default", "unique", "constraint", "view", "with", "returning", "asc", "desc", "begin", "commit", "rollback", "transaction",
                   "SELECT", "FROM", "WHERE", "INSERT", "INTO", "VALUES", "UPDATE", "SET", "DELETE", "CREATE", "TABLE", "DROP", "ALTER", "ADD", "COLUMN", "INDEX", "PRIMARY", "KEY", "FOREIGN", "REFERENCES", "JOIN", "LEFT", "RIGHT", "INNER", "OUTER", "FULL", "ON", "AND", "OR", "NOT", "NULL", "IS", "IN", "LIKE", "BETWEEN", "GROUP", "BY", "ORDER", "HAVING", "LIMIT", "OFFSET", "AS", "DISTINCT", "UNION", "ALL", "EXISTS", "CASE", "WHEN", "THEN", "ELSE", "END", "DEFAULT", "UNIQUE", "CONSTRAINT", "VIEW", "WITH", "RETURNING", "ASC", "DESC", "BEGIN", "COMMIT", "ROLLBACK", "TRANSACTION"],
        types: ["int", "integer", "bigint", "smallint", "text", "varchar", "char", "boolean", "date", "timestamp", "float", "real", "double", "decimal", "numeric", "serial", "uuid", "json", "jsonb", "blob",
                "INT", "INTEGER", "BIGINT", "SMALLINT", "TEXT", "VARCHAR", "CHAR", "BOOLEAN", "DATE", "TIMESTAMP", "FLOAT", "REAL", "DOUBLE", "DECIMAL", "NUMERIC", "SERIAL", "UUID", "JSON", "JSONB", "BLOB"],
        constants: ["true", "false", "TRUE", "FALSE"],
        stringPatterns: [#"'(?:''|[^'])*'"#, #""[^"\n]*""#],
        capitalizedAreTypes: false
    )

    static let dockerfile = Language(
        id: "dockerfile", name: "Dockerfile", extensions: ["dockerfile"], fileNames: ["dockerfile", "containerfile"],
        lineComment: "#",
        keywords: ["FROM", "RUN", "CMD", "LABEL", "EXPOSE", "ENV", "ADD", "COPY", "ENTRYPOINT", "VOLUME", "USER", "WORKDIR", "ARG", "ONBUILD", "STOPSIGNAL", "HEALTHCHECK", "SHELL", "AS"],
        stringPatterns: [#""(?:\\.|[^"\\\n])*""#, #"'[^'\n]*'"#],
        extraRules: [(#"\$\{?[A-Za-z_]\w*\}?"#, .attribute)],
        capitalizedAreTypes: false, functionCalls: false
    )

    static let makefile = Language(
        id: "makefile", name: "Makefile", extensions: ["mk", "make"], fileNames: ["makefile", "gnumakefile"],
        lineComment: "#",
        keywords: ["include", "define", "endef", "ifeq", "ifneq", "ifdef", "ifndef", "else", "endif", "export", ".PHONY"],
        stringPatterns: [#""(?:\\.|[^"\\\n])*""#, #"'[^'\n]*'"#],
        extraRules: [(#"^[\w./%-]+(?=\s*:(?!=))"#, .function), (#"\$[({][^)}]+[)}]|\$[@<^*?]"#, .attribute)],
        capitalizedAreTypes: false, functionCalls: false
    )

    static let all: [Language] = [swift, typescript, javascript, astro, svelte, vue, python, json, html, xml, css, markdown, shell, yaml, toml, c, csharp, go, rust, java, kotlin, dart, lua, zig, ruby, php, sql, dockerfile, makefile, plainText]
}
