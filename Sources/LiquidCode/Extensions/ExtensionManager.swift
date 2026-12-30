import SwiftUI

struct ExtensionInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let publisher: String
    let version: String
    let summary: String
    let symbol: String
    let colors: [Color]
    let categories: [String]
    let readme: String
}

/// Built-in extension gallery. Installing an extension turns on its features.
@MainActor
final class ExtensionManager: ObservableObject {
    static let shared = ExtensionManager()

    static let claudeID = "anthropic.claude"
    static let markdownID = "liquidcode.markdown-preview"
    static let themesID = "liquidcode.glass-themes"
    static let discordID = "liquidcode.discord-presence"

    @Published private(set) var installed: Set<String>
    @Published private(set) var installing: Set<String> = []

    let catalog: [ExtensionInfo] = [
        ExtensionInfo(
            id: claudeID, name: "Claude", publisher: "Anthropic", version: "1.0.0",
            summary: "Chat with Claude, and let it read, edit, and run code in your workspace.",
            symbol: "sparkle", colors: [Color(red: 0.85, green: 0.47, blue: 0.34), Color(red: 0.93, green: 0.65, blue: 0.45)],
            categories: ["AI", "Chat", "Agents"],
            readme: """
            # Claude for LiquidCode

            Use Claude without leaving the editor. Claude can explain code, answer questions, \
            and make changes across your project. Files it edits update live in your tabs.

            ## Two ways to connect

            **Claude Code (recommended):** if you have the Claude Code CLI installed and signed in, \
            LiquidCode drives it directly with your existing account, sessions, and settings. \
            Install it with:

            ```
            curl -fsSL https://claude.ai/install.sh | bash
            ```

            **Claude API:** paste an Anthropic API key from [platform.claude.com](https://platform.claude.com/settings/keys). \
            LiquidCode runs its own agent loop with tools to read, search, edit files and run commands. \
            Edits and commands ask for your approval unless you turn on auto-approve.

            ## Features

            - Side panel chat with streaming responses and visible tool activity
            - Sends your current file and selection as context
            - **Ask Claude About Selection** from the Command Palette (⇧⌘P)
            - Choose Opus, Sonnet, Haiku, or Fable models and reasoning effort
            - Conversations resume across messages (Claude Code sessions)

            ## Shortcuts

            | Action | Shortcut |
            | --- | --- |
            | Toggle Claude panel | ⇧⌘L |
            | Send message | ↩ |
            | New line | ⇧↩ |
            """),
        ExtensionInfo(
            id: markdownID, name: "Markdown Preview", publisher: "LiquidCode", version: "1.2.0",
            summary: "Rendered, live-updating previews for Markdown files.",
            symbol: "text.document", colors: [.blue, .cyan],
            categories: ["Languages", "Preview"],
            readme: """
            # Markdown Preview

            Adds an **Open Preview** button to the editor toolbar for `.md` files, plus a \
            *Markdown: Open Preview* command. Previews update as you type, render GitHub-flavored \
            tables, task lists, and syntax-highlighted code blocks.
            """),
        ExtensionInfo(
            id: discordID, name: "Discord Rich Presence", publisher: "LiquidCode", version: "1.0.0",
            summary: "Show what you're working on in LiquidCode as your Discord status.",
            symbol: "person.2.wave.2.fill", colors: [Color(red: 0.35, green: 0.4, blue: 0.95), Color(red: 0.5, green: 0.55, blue: 1)],
            categories: ["Social", "Status"],
            readme: """
            # Discord Rich Presence

            Lets your friends see what you're building. Your Discord profile shows something like:

            > **Playing LiquidCode**
            > Editing ContentView.swift
            > Workspace: my-app (main)
            > 00:42 elapsed

            It talks directly to the Discord desktop app on your Mac. Nothing goes through a server.

            ## Setup (one time, about 2 minutes)

            1. Open the [Discord Developer Portal](https://discord.com/developers/applications) and click **New Application**. \
            Name it **LiquidCode**. Discord shows this name after "Playing".
            2. Copy the **Application ID** from *General Information*.
            3. Paste it in **Settings → Discord Rich Presence → Application ID**.
            4. *(Optional, for images)* Under **Rich Presence → Art Assets**, upload a logo named `liquidcode`. \
            You can also add language icons named after the language: `swift`, `typescript`, `javascript`, `python`, \
            `rust`, `go`, `java`, `c`, `ruby`, `php`, `html`, `css`, `json`, `markdown`, `shell`, `yaml`, `sql`.

            Make sure the Discord desktop app is running and that **Settings → Activity Privacy → Share your detected \
            activities with others** is turned on in Discord.

            ## Privacy

            You choose exactly what's shared: file names, project name, Git branch, language icon, elapsed time, \
            Claude activity, and an optional "View Repository" button. After a few minutes away from your Mac, \
            your status switches to *Idle*. Uninstalling the extension clears your status right away.
            """),
        ExtensionInfo(
            id: themesID, name: "Glass Themes", publisher: "LiquidCode", version: "1.0.3",
            summary: "Extra syntax colour themes tuned for Liquid Glass: Aurora, Solar Flare, Frosted Mono.",
            symbol: "paintpalette", colors: [.purple, .pink],
            categories: ["Themes"],
            readme: """
            # Glass Themes

            Three syntax themes designed to stay legible on top of translucent glass, each with light and dark variants.

            - **Aurora**: soft pastels
            - **Solar Flare**: warm ambers and reds
            - **Frosted Mono**: monochrome, for distraction-free writing

            Choose a theme in **Settings → Editor → Syntax Theme**.
            """),
    ]

    private init() {
        installed = Set(UserDefaults.standard.stringArray(forKey: "extensions.installed") ?? [])
    }

    func info(for id: String) -> ExtensionInfo? { catalog.first { $0.id == id } }
    func isInstalled(_ id: String) -> Bool { installed.contains(id) }

    func install(_ id: String) {
        guard !installed.contains(id), !installing.contains(id) else { return }
        withAnimation(.smooth) { _ = installing.insert(id) }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(.bouncy) {
                installing.remove(id)
                installed.insert(id)
            }
            persist()
            let name = info(for: id)?.name ?? id
            Workspace.shared.toastMessage("Installed \(name)")
            if id == ExtensionManager.claudeID {
                withAnimation(.smooth) { Workspace.shared.showClaudePanel = true }
            }
            EditorHostCache.rehighlightAll()
            if id == ExtensionManager.discordID { DiscordPresence.shared.refreshConnection() }
        }
    }

    func uninstall(_ id: String) {
        withAnimation(.smooth) { _ = installed.remove(id) }
        persist()
        if id == ExtensionManager.claudeID { Workspace.shared.showClaudePanel = false }
        if id == ExtensionManager.themesID { EditorHostCache.rehighlightAll() }
        if id == ExtensionManager.discordID { DiscordPresence.shared.refreshConnection() }
    }

    private func persist() {
        UserDefaults.standard.set(Array(installed), forKey: "extensions.installed")
    }
}
