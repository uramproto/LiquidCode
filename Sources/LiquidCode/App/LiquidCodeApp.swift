import SwiftUI
import AppKit

@main
struct LiquidCodeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The main window is owned by AppDelegate (see `MainWindow`) so it always
        // appears, including when the app is launched to open files or folders.
        // This scene only exists to carry the menu bar commands.
        Settings { EmptyView() }
            .commands {
                LiquidCommands(workspace: Workspace.shared, settings: AppSettings.shared)
            }
    }
}

/// SwiftUI root with all shared state injected.
struct RootView: View {
    @ObservedObject var workspace = Workspace.shared
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        ContentView()
            .environmentObject(workspace)
            .environmentObject(settings)
            .environmentObject(ExtensionManager.shared)
            .environmentObject(GitHubAuth.shared)
            .environmentObject(workspace.git)
            .environmentObject(workspace.search)
            .environmentObject(workspace.terminals)
            .environmentObject(ClaudeChat.shared)
            .preferredColorScheme(settings.appearance.colorScheme)
            .frame(minWidth: 900, minHeight: 560)
    }
}

@MainActor
enum MainWindow {
    private(set) static var window: NSWindow?

    static func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 920),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "LiquidCode"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.tabbingMode = .disallowed
        w.minSize = NSSize(width: 900, height: 560)
        w.contentView = NSHostingView(rootView: RootView())
        if !w.setFrameUsingName("LiquidCodeMain") { w.center() }
        w.setFrameAutosaveName("LiquidCodeMain")
        window = w
        w.makeKeyAndOrderFront(nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Allows `swift run` (no .app bundle) to behave like a normal foreground app.
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let index = CommandLine.arguments.firstIndex(of: "--render-icon"),
           CommandLine.arguments.count > index + 1 {
            AppIconRenderer.writePNG(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            exit(0)
        }
        if CommandLine.arguments.contains("--self-test") {
            exit(SelfTest.run())
        }
        if let i = CommandLine.arguments.firstIndex(of: "--lsp-test"), CommandLine.arguments.count > i + 2 {
            let args = Array(CommandLine.arguments[(i + 1)...])
            Task { @MainActor in exit(await LSPSelfTest.run(folder: args[0], files: Array(args.dropFirst()))) }
            return
        }
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApp.applicationIconImage = AppIconRenderer.image(size: 512)
        }
        MainWindow.show()
        NSApp.activate()
        ShellEnvironment.shared.warmUp()
        DiscordPresence.shared.start()
        LanguageServices.shared.start()
        handleLaunchArguments()
        // ⌘W closes the active tab (like VS Code), not the window.
        DispatchQueue.main.async { Self.releaseWindowCloseShortcut(in: NSApp.mainMenu) }
    }

    /// `LiquidCode [folder|file…] [--sidebar explorer|search|sourceControl|extensions] [--panel] [--settings] [--claude]`
    private func handleLaunchArguments() {
        let args = Array(CommandLine.arguments.dropFirst())
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            MainActor.assumeIsolated {
                let ws = Workspace.shared
                var i = 0
                while i < args.count {
                    let a = args[i]
                    switch a {
                    case "--sidebar":
                        if i + 1 < args.count, let s = SidebarSection(rawValue: args[i + 1]) { ws.sidebarSection = s; ws.showSidebar = true }
                        i += 1
                    case "--panel": ws.showPanel = true
                    case "--problems": ws.showPanel = true; ws.panelTab = .problems
                    case "--settings": ws.openSpecial(.settings)
                    case "--claude":
                        ExtensionManager.shared.install(ExtensionManager.claudeID)
                        ws.showClaudePanel = true
                    case "--palette": ws.showPalette(.commands)
                    case "--discord":
                        ExtensionManager.shared.install(ExtensionManager.discordID)
                        ws.openSpecial(.settings)
                    default:
                        guard !a.hasPrefix("-") else { break }
                        let url = URL(fileURLWithPath: a, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
                        var dir: ObjCBool = false
                        if FileManager.default.fileExists(atPath: url.path, isDirectory: &dir) {
                            if dir.boolValue {
                                ws.openFolder(url)
                            } else {
                                ws.openFile(url)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { ws.revealActiveInExplorer() }
                            }
                        }
                    }
                    i += 1
                }
            }
        }
    }

    private static func releaseWindowCloseShortcut(in menu: NSMenu?) {
        for item in menu?.items ?? [] {
            if item.action == #selector(NSWindow.performClose(_:)) && item.keyEquivalent == "w" {
                item.keyEquivalent = "w"
                item.keyEquivalentModifierMask = [.command, .shift]
            }
            releaseWindowCloseShortcut(in: item.submenu)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            Workspace.shared.confirmDiscardUnsaved() ? .terminateNow : .terminateCancel
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { MainWindow.show() }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    Workspace.shared.openFolder(url)
                } else {
                    Workspace.shared.openFile(url)
                }
            }
        }
    }
}
