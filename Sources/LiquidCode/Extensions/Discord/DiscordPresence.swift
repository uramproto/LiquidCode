import SwiftUI
import Combine
import CoreGraphics

/// Shows what you're working on in LiquidCode as your Discord activity.
@MainActor
final class DiscordPresence: ObservableObject {
    static let shared = DiscordPresence()

    enum Status: Equatable {
        case off
        case needsClientID
        case connecting
        case connected(username: String?)
        case discordNotRunning
        case error(String)

        var label: String {
            switch self {
            case .off: "Off"
            case .needsClientID: "Add an Application ID"
            case .connecting: "Connecting…"
            case .connected(let name): name.map { "Connected as \($0)" } ?? "Connected"
            case .discordNotRunning: "Discord isn't running"
            case .error(let m): m
            }
        }

        var isConnected: Bool { if case .connected = self { true } else { false } }
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var preview: (details: String, state: String)?

    private let ipc = DiscordIPC()
    private var cancellables = Set<AnyCancellable>()
    private var retryTimer: Timer?
    private var idleTimer: Timer?
    private var lastSent: [String: String]?
    private var lastSendTime = Date.distantPast
    private var pendingWork: DispatchWorkItem?
    private var sessionStart = Date()
    private var startedForRoot: URL?
    private var started = false

    static let minInterval: TimeInterval = 4 // Discord allows ~5 updates per 20s.

    private var settings: AppSettings { .shared }
    private var isInstalled: Bool { ExtensionManager.shared.isInstalled(ExtensionManager.discordID) }

    private init() {
        ipc.onEvent = { [weak self] event in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(event) } }
        }
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { refreshConnection(); return }
        started = true
        let ws = Workspace.shared
        let triggers: [AnyPublisher<Void, Never>] = [
            ws.$activeTabID.map { _ in () }.eraseToAnyPublisher(),
            ws.$rootURL.map { _ in () }.eraseToAnyPublisher(),
            ws.$tabs.map { _ in () }.eraseToAnyPublisher(),
            ws.git.$status.map { _ in () }.eraseToAnyPublisher(),
            ClaudeChat.shared.$isRunning.map { _ in () }.eraseToAnyPublisher(),
            settings.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(triggers)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] in self?.scheduleUpdate() }
            .store(in: &cancellables)
        settings.$discordClientID
            .removeDuplicates()
            .debounce(for: .milliseconds(800), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reconnect() }
            .store(in: &cancellables)
        idleTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            MainActor.assumeIsolated { DiscordPresence.shared.scheduleUpdate() }
        }
        refreshConnection()
    }

    /// Connects or disconnects to match the extension's install state.
    func refreshConnection() {
        guard isInstalled else {
            retryTimer?.invalidate()
            if status != .off {
                ipc.setActivity(nil)
                ipc.disconnect()
            }
            lastSent = nil
            status = .off
            return
        }
        let id = settings.discordClientID.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { status = .needsClientID; return }
        guard !ipc.isConnected else { scheduleUpdate(); return }
        status = .connecting
        ipc.connect(clientID: id)
    }

    func reconnect() {
        ipc.disconnect()
        lastSent = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.refreshConnection() }
    }

    private func handle(_ event: DiscordIPC.Event) {
        switch event {
        case .ready(let name):
            retryTimer?.invalidate()
            status = .connected(username: name)
            lastSent = nil
            scheduleUpdate()
        case .closed(let reason):
            lastSent = nil
            guard isInstalled else { status = .off; return }
            if reason == nil { return } // we closed it on purpose
            if reason == "Discord isn't running" {
                status = .discordNotRunning
            } else {
                status = .error(reason ?? "Disconnected")
            }
            scheduleRetry()
        case .error(let message):
            status = .error(message)
        }
    }

    private func scheduleRetry() {
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { _ in
            MainActor.assumeIsolated { DiscordPresence.shared.refreshConnection() }
        }
    }

    // MARK: Activity

    private func scheduleUpdate() {
        let activity = buildActivity()
        preview = activity.map { ($0["details"] as? String ?? "", $0["state"] as? String ?? "") }
        guard status.isConnected else { return }
        pendingWork?.cancel()
        let wait = max(0, DiscordPresence.minInterval - Date().timeIntervalSince(lastSendTime))
        let work = DispatchWorkItem { [weak self] in self?.send(activity) }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    private func send(_ activity: [String: Any]?) {
        let fingerprint = activity.map(Self.fingerprint)
        guard fingerprint != lastSent else { return }
        lastSent = fingerprint
        lastSendTime = Date()
        ipc.setActivity(activity)
    }

    private static func fingerprint(_ a: [String: Any]) -> [String: String] {
        var f: [String: String] = [:]
        for (k, v) in a { f[k] = "\(v)" }
        return f
    }

    private var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Builds the activity payload, honouring the privacy settings.
    func buildActivity() -> [String: Any]? {
        let ws = Workspace.shared
        if settings.discordHideWhenNoFolder && ws.rootURL == nil { return nil }

        if ws.rootURL != startedForRoot {
            startedForRoot = ws.rootURL
            sessionStart = Date()
        }

        let idle = settings.discordIdleMinutes > 0 && idleSeconds > Double(settings.discordIdleMinutes) * 60
        let tab = ws.activeTab
        var details: String
        var language: Language?

        if idle {
            details = "Idle"
        } else if ClaudeChat.shared.isRunning && settings.discordShowClaude {
            details = "Building with Claude"
        } else {
            switch tab?.content {
            case .code(let doc):
                language = doc.language
                details = settings.discordShowFileName ? "Editing \(doc.url.lastPathComponent)" : "Editing a \(doc.language.name) file"
            case .markdownPreview(let doc):
                details = settings.discordShowFileName ? "Previewing \(doc.url.lastPathComponent)" : "Previewing Markdown"
            case .diff:
                details = "Reviewing changes"
            case .image, .media, .pdf, .binary:
                details = settings.discordShowFileName ? "Viewing \(tab?.title ?? "a file")" : "Viewing a file"
            case .settings:
                details = "Tweaking settings"
            case .extensionDetail:
                details = "Browsing extensions"
            case .welcome, .none:
                details = ws.rootURL == nil ? "Getting started" : "Browsing files"
            }
        }

        var state: String
        if let root = ws.rootURL, settings.discordShowProject {
            state = "Workspace: \(root.lastPathComponent)"
            if settings.discordShowBranch, ws.git.isRepo, !ws.git.status.branch.isEmpty {
                state += " (\(ws.git.status.branch))"
            }
        } else if ws.rootURL != nil {
            state = "In a workspace"
        } else {
            state = "No folder open"
        }

        var assets: [String: Any] = [
            "large_image": settings.discordLargeImageKey.isEmpty ? "liquidcode" : settings.discordLargeImageKey,
            "large_text": "LiquidCode",
        ]
        if let language, settings.discordShowLanguageIcon, language.id != Language.plainText.id {
            // Small image uses the language id as the asset key (e.g. "swift", "python").
            assets = [
                "large_image": language.id,
                "large_text": language.name,
                "small_image": settings.discordLargeImageKey.isEmpty ? "liquidcode" : settings.discordLargeImageKey,
                "small_text": "LiquidCode",
            ]
        }

        var activity: [String: Any] = [
            "details": Self.clamp(details),
            "state": Self.clamp(state),
            "assets": assets,
            "instance": false,
        ]
        if settings.discordShowElapsed {
            activity["timestamps"] = ["start": Int(sessionStart.timeIntervalSince1970)]
        }
        if settings.discordShowRepoButton, let url = publicRepoURL() {
            activity["buttons"] = [["label": "View Repository", "url": url]]
        }
        return activity
    }

    /// Discord requires 2–128 characters.
    private static func clamp(_ s: String) -> String {
        var s = s
        if s.count < 2 { s += "  " }
        return s.count > 128 ? String(s.prefix(127)) + "…" : s
    }

    private func publicRepoURL() -> String? {
        guard let origin = Workspace.shared.git.remotes["origin"], origin.contains("github.com") else { return nil }
        var url = origin
        if url.hasPrefix("git@github.com:") { url = "https://github.com/" + url.dropFirst("git@github.com:".count) }
        if url.hasSuffix(".git") { url = String(url.dropLast(4)) }
        if let at = url.range(of: "@github.com") { url = "https://github.com" + url[at.upperBound...] }
        return url.hasPrefix("https://") ? url : nil
    }
}
