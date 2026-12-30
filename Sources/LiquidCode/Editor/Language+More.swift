import Foundation

/// Grammars for component formats and additional languages.
extension Language {
    /// HTML markup rules shared by Astro, Svelte and Vue.
    static let htmlTagRules: [(String, TokenKind)] = [
        (#"</?[A-Za-z][\w:.-]*"#, .tag), (#"/?>"#, .tag), (#"\s[A-Za-z_:@#][\w:.-]*(?==)"#, .property), (#"&\w+;"#, .constant),
    ]

    static let componentStrings = [#""(?:\\.|[^"\\\n])*""#, #"'(?:\\.|[^'\\\n])*'"#, #"`(?:\\.|[^`\\])*`"#]

    static let astro = Language(
        id: "astro", name: "Astro", extensions: ["astro"],
        blockComment: ("<!--", "-->"),
        keywords: javascript.keywords + ["interface", "type"],
        constants: javascript.constants,
        stringPatterns: componentStrings,
        extraRules: htmlTagRules + [(#"^---\s*$"#, .preprocessor), (#"^\s*//.*$"#, .comment)]
    )

    static let svelte = Language(
        id: "svelte", name: "Svelte", extensions: ["svelte"],
        blockComment: ("<!--", "-->"),
        keywords: javascript.keywords,
        constants: javascript.constants,
        stringPatterns: componentStrings,
        extraRules: htmlTagRules + [(#"\{[#/:@][a-z]+"#, .preprocessor), (#"^\s*//.*$"#, .comment)]
    )

    static let vue = Language(
        id: "vue", name: "Vue", extensions: ["vue"],
        blockComment: ("<!--", "-->"),
        keywords: javascript.keywords,
        constants: javascript.constants,
        stringPatterns: componentStrings,
        extraRules: htmlTagRules + [(#"\s(?:v-[\w-]+|:[\w-]+|@[\w-]+)(?==)"#, .attribute), (#"^\s*//.*$"#, .comment)]
    )

    static let kotlin = Language(
        id: "kotlin", name: "Kotlin", extensions: ["kt", "kts"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["as", "break", "class", "continue", "do", "else", "for", "fun", "if", "in", "interface", "is", "object", "package", "return", "super", "this", "throw", "try", "typealias", "typeof", "val", "var", "when", "while", "by", "catch", "constructor", "finally", "get", "import", "init", "set", "where", "actual", "abstract", "annotation", "companion", "const", "crossinline", "data", "enum", "expect", "external", "final", "infix", "inline", "inner", "internal", "lateinit", "noinline", "open", "operator", "out", "override", "private", "protected", "public", "reified", "sealed", "suspend", "tailrec", "vararg", "value"],
        constants: ["true", "false", "null"],
        stringPatterns: [#""""[\s\S]*?(?:"""|\z)"#, #""(?:\\.|[^"\\\n])*""#, #"'(?:\\.|[^'\\\n])*'"#],
        extraRules: [(#"@[A-Za-z_]\w*"#, .attribute)]
    )

    static let csharp = Language(
        id: "csharp", name: "C#", extensions: ["cs", "csx"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["abstract", "as", "base", "bool", "break", "byte", "case", "catch", "char", "checked", "class", "const", "continue", "decimal", "default", "delegate", "do", "double", "else", "enum", "event", "explicit", "extern", "finally", "fixed", "float", "for", "foreach", "goto", "if", "implicit", "in", "int", "interface", "internal", "is", "lock", "long", "namespace", "new", "object", "operator", "out", "override", "params", "private", "protected", "public", "readonly", "record", "ref", "return", "sbyte", "sealed", "short", "sizeof", "stackalloc", "static", "string", "struct", "switch", "this", "throw", "try", "typeof", "uint", "ulong", "unchecked", "unsafe", "ushort", "using", "var", "virtual", "void", "volatile", "while", "async", "await", "get", "set", "init", "yield", "partial", "where", "required"],
        constants: ["true", "false", "null"],
        stringPatterns: [#"\$?@?"(?:\\.|""|[^"\\\n])*""#, #"'(?:\\.|[^'\\\n])*'"#],
        extraRules: [(#"^\s*#\w+.*$"#, .preprocessor), (#"\[[A-Z]\w*(?:\(.*?\))?\]"#, .attribute)]
    )

    static let lua = Language(
        id: "lua", name: "Lua", extensions: ["lua"],
        lineComment: "--", blockComment: ("--[[", "]]"),
        keywords: ["and", "break", "do", "else", "elseif", "end", "for", "function", "goto", "if", "in", "local", "not", "or", "repeat", "return", "then", "until", "while", "self"],
        constants: ["true", "false", "nil"],
        stringPatterns: [#"\[\[[\s\S]*?\]\]"#, #""(?:\\.|[^"\\\n])*""#, #"'(?:\\.|[^'\\\n])*'"#],
        capitalizedAreTypes: false
    )

    static let dart = Language(
        id: "dart", name: "Dart", extensions: ["dart"],
        lineComment: "//", blockComment: ("/*", "*/"),
        keywords: ["abstract", "as", "assert", "async", "await", "base", "break", "case", "catch", "class", "const", "continue", "covariant", "default", "deferred", "do", "dynamic", "else", "enum", "export", "extends", "extension", "external", "factory", "final", "finally", "for", "get", "hide", "if", "implements", "import", "in", "interface", "is", "late", "library", "mixin", "new", "on", "operator", "part", "required", "rethrow", "return", "sealed", "set", "show", "static", "super", "switch", "sync", "this", "throw", "try", "typedef", "var", "void", "when", "while", "with", "yield"],
        constants: ["true", "false", "null"],
        stringPatterns: [#"r?'''[\s\S]*?(?:'''|\z)"#, #"r?"""[\s\S]*?(?:"""|\z)"#, #"r?"(?:\\.|[^"\\\n])*""#, #"r?'(?:\\.|[^'\\\n])*'"#],
        extraRules: [(#"@[A-Za-z_]\w*"#, .attribute)]
    )

    static let zig = Language(
        id: "zig", name: "Zig", extensions: ["zig", "zon"],
        lineComment: "//",
        keywords: ["addrspace", "align", "allowzero", "and", "anyframe", "anytype", "asm", "async", "await", "break", "callconv", "catch", "comptime", "const", "continue", "defer", "else", "enum", "errdefer", "error", "export", "extern", "fn", "for", "if", "inline", "linksection", "noalias", "noinline", "nosuspend", "opaque", "or", "orelse", "packed", "pub", "resume", "return", "struct", "suspend", "switch", "test", "threadlocal", "try", "union", "unreachable", "usingnamespace", "var", "volatile", "while"],
        types: ["i8", "u8", "i16", "u16", "i32", "u32", "i64", "u64", "i128", "u128", "isize", "usize", "f16", "f32", "f64", "f80", "f128", "bool", "void", "noreturn", "type", "anyerror", "comptime_int", "comptime_float"],
        constants: ["true", "false", "null", "undefined"],
        stringPatterns: [#""(?:\\.|[^"\\\n])*""#, #"'(?:\\.|[^'\\\n])*'"#, #"\\\\[^\n]*"#],
        extraRules: [(#"@[A-Za-z_]\w*"#, .preprocessor)]
    )
}
