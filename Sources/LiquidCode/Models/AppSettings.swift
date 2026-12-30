import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, dark, light
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .dark: .dark
        case .light: .light
        }
    }
}

enum BackdropStyle: String, CaseIterable, Identifiable {
    case glass, clearGlass, aurora, ocean, sunset, graphite
    var id: String { rawValue }
    var label: String {
        switch self {
        case .glass: "Liquid Glass"
        case .clearGlass: "Clear Glass"
        case .aurora: "Aurora"
        case .ocean: "Ocean"
        case .sunset: "Sunset"
        case .graphite: "Graphite"
        }
    }
    /// Whether the window is transparent and shows what's behind it.
    var isTransparent: Bool { self == .glass || self == .clearGlass }
}

enum GlassTint: String, CaseIterable, Identifiable {
    case none, blue, purple, pink, orange, green, teal
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var color: Color {
        switch self {
        case .none: .accentColor
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .orange: .orange
        case .green: .green
        case .teal: .teal
        }
    }
}

enum ClaudeBackend: String, CaseIterable, Identifiable {
    case claudeCode, api
    var id: String { rawValue }
    var label: String {
        switch self {
        case .claudeCode: "Claude Code (CLI)"
        case .api: "Claude API"
        }
    }
}

/// Persistent user preferences. Each property writes through to UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var fontSize: Double { didSet { d.set(fontSize, forKey: "editor.fontSize") } }
    @Published var tabSize: Int { didSet { d.set(tabSize, forKey: "editor.tabSize") } }
    @Published var insertSpaces: Bool { didSet { d.set(insertSpaces, forKey: "editor.insertSpaces") } }
    @Published var wordWrap: Bool { didSet { d.set(wordWrap, forKey: "editor.wordWrap") } }
    @Published var showLineNumbers: Bool { didSet { d.set(showLineNumbers, forKey: "editor.lineNumbers") } }
    @Published var highlightCurrentLine: Bool { didSet { d.set(highlightCurrentLine, forKey: "editor.highlightLine") } }
    @Published var autoClosePairs: Bool { didSet { d.set(autoClosePairs, forKey: "editor.autoClose") } }
    @Published var autoSave: Bool { didSet { d.set(autoSave, forKey: "files.autoSave") } }
    @Published var syntaxTheme: String { didSet { d.set(syntaxTheme, forKey: "editor.theme") } }
    @Published var appearance: AppearanceMode { didSet { d.set(appearance.rawValue, forKey: "ui.appearance") } }
    @Published var backdrop: BackdropStyle { didSet { d.set(backdrop.rawValue, forKey: "ui.backdrop") } }
    @Published var glassTint: GlassTint { didSet { d.set(glassTint.rawValue, forKey: "ui.tint") } }
    /// How strongly the window glass is tinted (0 = fully see-through, 1 = nearly solid).
    @Published var backdropTintStrength: Double { didSet { d.set(backdropTintStrength, forKey: "ui.backdropTint") } }
    @Published var showHiddenFiles: Bool { didSet { d.set(showHiddenFiles, forKey: "files.showHidden") } }

    @Published var claudeBackend: ClaudeBackend { didSet { d.set(claudeBackend.rawValue, forKey: "claude.backend") } }
    @Published var claudeModel: String { didSet { d.set(claudeModel, forKey: "claude.model") } }
    @Published var claudeEffort: String { didSet { d.set(claudeEffort, forKey: "claude.effort") } }
    @Published var claudePermissionMode: String { didSet { d.set(claudePermissionMode, forKey: "claude.permissionMode") } }
    @Published var claudeAutoApproveEdits: Bool { didSet { d.set(claudeAutoApproveEdits, forKey: "claude.autoApproveEdits") } }
    @Published var claudeCLIPath: String { didSet { d.set(claudeCLIPath, forKey: "claude.cliPath") } }

    @Published var githubClientID: String { didSet { d.set(githubClientID, forKey: "github.clientID") } }

    @Published var lspEnabled: Bool { didSet { d.set(lspEnabled, forKey: "lsp.enabled") } }
    @Published var lspAutoInstall: Bool { didSet { d.set(lspAutoInstall, forKey: "lsp.autoInstall") } }
    @Published var formatOnSave: Bool { didSet { d.set(formatOnSave, forKey: "editor.formatOnSave") } }
    @Published var lspDisabled: Set<String> { didSet { d.set(Array(lspDisabled), forKey: "lsp.disabled") } }

    @Published var discordClientID: String { didSet { d.set(discordClientID, forKey: "discord.clientID") } }
    @Published var discordShowFileName: Bool { didSet { d.set(discordShowFileName, forKey: "discord.showFile") } }
    @Published var discordShowProject: Bool { didSet { d.set(discordShowProject, forKey: "discord.showProject") } }
    @Published var discordShowBranch: Bool { didSet { d.set(discordShowBranch, forKey: "discord.showBranch") } }
    @Published var discordShowLanguageIcon: Bool { didSet { d.set(discordShowLanguageIcon, forKey: "discord.showLanguage") } }
    @Published var discordShowElapsed: Bool { didSet { d.set(discordShowElapsed, forKey: "discord.showElapsed") } }
    @Published var discordShowClaude: Bool { didSet { d.set(discordShowClaude, forKey: "discord.showClaude") } }
    @Published var discordShowRepoButton: Bool { didSet { d.set(discordShowRepoButton, forKey: "discord.repoButton") } }
    @Published var discordHideWhenNoFolder: Bool { didSet { d.set(discordHideWhenNoFolder, forKey: "discord.hideNoFolder") } }
    @Published var discordIdleMinutes: Int { didSet { d.set(discordIdleMinutes, forKey: "discord.idleMinutes") } }
    @Published var discordLargeImageKey: String { didSet { d.set(discordLargeImageKey, forKey: "discord.largeImage") } }

    private init() {
        d.register(defaults: [
            "editor.fontSize": 13.0,
            "editor.tabSize": 4,
            "editor.insertSpaces": true,
            "editor.wordWrap": false,
            "editor.lineNumbers": true,
            "editor.highlightLine": true,
            "editor.autoClose": true,
            "files.autoSave": false,
            "editor.theme": "Liquid",
            "ui.appearance": AppearanceMode.system.rawValue,
            "ui.backdrop": BackdropStyle.glass.rawValue,
            "ui.backdropTint": 0.3,
            "ui.tint": GlassTint.none.rawValue,
            "files.showHidden": false,
            "claude.backend": ClaudeBackend.claudeCode.rawValue,
            "claude.model": "claude-opus-5-5",
            "claude.effort": "high",
            "claude.permissionMode": "acceptEdits",
            "claude.autoApproveEdits": false,
            "claude.cliPath": "",
            "github.clientID": (Bundle.main.object(forInfoDictionaryKey: "LCGitHubClientID") as? String) ?? "",
            "lsp.enabled": true,
            "lsp.autoInstall": true,
            "editor.formatOnSave": false,
            "discord.clientID": (Bundle.main.object(forInfoDictionaryKey: "LCDiscordClientID") as? String) ?? "",
            "discord.showFile": true,
            "discord.showProject": true,
            "discord.showBranch": false,
            "discord.showLanguage": true,
            "discord.showElapsed": true,
            "discord.showClaude": true,
            "discord.repoButton": false,
            "discord.hideNoFolder": false,
            "discord.idleMinutes": 10,
            "discord.largeImage": "liquidcode",
        ])
        fontSize = d.double(forKey: "editor.fontSize")
        tabSize = d.integer(forKey: "editor.tabSize")
        insertSpaces = d.bool(forKey: "editor.insertSpaces")
        wordWrap = d.bool(forKey: "editor.wordWrap")
        showLineNumbers = d.bool(forKey: "editor.lineNumbers")
        highlightCurrentLine = d.bool(forKey: "editor.highlightLine")
        autoClosePairs = d.bool(forKey: "editor.autoClose")
        autoSave = d.bool(forKey: "files.autoSave")
        syntaxTheme = d.string(forKey: "editor.theme") ?? "Liquid"
        appearance = AppearanceMode(rawValue: d.string(forKey: "ui.appearance") ?? "") ?? .system
        backdrop = BackdropStyle(rawValue: d.string(forKey: "ui.backdrop") ?? "") ?? .glass
        backdropTintStrength = d.double(forKey: "ui.backdropTint")
        glassTint = GlassTint(rawValue: d.string(forKey: "ui.tint") ?? "") ?? .none
        showHiddenFiles = d.bool(forKey: "files.showHidden")
        claudeBackend = ClaudeBackend(rawValue: d.string(forKey: "claude.backend") ?? "") ?? .claudeCode
        claudeModel = d.string(forKey: "claude.model") ?? "claude-opus-5-5"
        claudeEffort = d.string(forKey: "claude.effort") ?? "high"
        claudePermissionMode = d.string(forKey: "claude.permissionMode") ?? "acceptEdits"
        claudeAutoApproveEdits = d.bool(forKey: "claude.autoApproveEdits")
        claudeCLIPath = d.string(forKey: "claude.cliPath") ?? ""
        githubClientID = d.string(forKey: "github.clientID") ?? ""
        lspEnabled = d.bool(forKey: "lsp.enabled")
        lspAutoInstall = d.bool(forKey: "lsp.autoInstall")
        formatOnSave = d.bool(forKey: "editor.formatOnSave")
        lspDisabled = Set(d.stringArray(forKey: "lsp.disabled") ?? [])
        discordClientID = d.string(forKey: "discord.clientID") ?? ""
        discordShowFileName = d.bool(forKey: "discord.showFile")
        discordShowProject = d.bool(forKey: "discord.showProject")
        discordShowBranch = d.bool(forKey: "discord.showBranch")
        discordShowLanguageIcon = d.bool(forKey: "discord.showLanguage")
        discordShowElapsed = d.bool(forKey: "discord.showElapsed")
        discordShowClaude = d.bool(forKey: "discord.showClaude")
        discordShowRepoButton = d.bool(forKey: "discord.repoButton")
        discordHideWhenNoFolder = d.bool(forKey: "discord.hideNoFolder")
        discordIdleMinutes = d.integer(forKey: "discord.idleMinutes")
        discordLargeImageKey = d.string(forKey: "discord.largeImage") ?? "liquidcode"
    }

    var editorFont: NSFont {
        NSFont.monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
    }

    var indentUnit: String {
        insertSpaces ? String(repeating: " ", count: max(1, tabSize)) : "\t"
    }
}
