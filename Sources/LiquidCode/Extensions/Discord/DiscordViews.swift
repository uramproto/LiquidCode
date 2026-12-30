import SwiftUI

struct DiscordSettingsRows: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var presence = DiscordPresence.shared

    var body: some View {
        SettingRow("Status", detail: presence.status.label) {
            HStack(spacing: 8) {
                Circle().fill(statusColor).frame(width: 9, height: 9)
                Button("Reconnect") { presence.reconnect() }.buttonStyle(.glass)
            }
        }
        SettingRow("Application ID", detail: "From a Discord app named “LiquidCode” at discord.com/developers/applications.") {
            HStack {
                TextField("123456789012345678", text: $settings.discordClientID)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .glassEffect(.clear.interactive(), in: .capsule)
                    .frame(width: 200)
                Link(destination: URL(string: "https://discord.com/developers/applications")!) {
                    Image(systemName: "arrow.up.right.square")
                }
                .help("Open the Discord Developer Portal")
            }
        }
        if let preview = presence.preview {
            SettingRow("Preview") {
                DiscordPreviewCard(details: preview.details, state: preview.state)
            }
        }
        SettingToggle("Show File Name", detail: "Otherwise shows only the language, e.g. “Editing a Swift file”.", isOn: $settings.discordShowFileName)
        SettingToggle("Show Project Name", isOn: $settings.discordShowProject)
        SettingToggle("Show Git Branch", isOn: $settings.discordShowBranch)
        SettingToggle("Show Language Icon", detail: "Uses art assets named after the language, e.g. “swift”.", isOn: $settings.discordShowLanguageIcon)
        SettingToggle("Show Elapsed Time", isOn: $settings.discordShowElapsed)
        SettingToggle("Show When Claude Is Working", isOn: $settings.discordShowClaude)
        SettingToggle("Show “View Repository” Button", detail: "Links to the GitHub origin. Only enable for public repos.", isOn: $settings.discordShowRepoButton)
        SettingToggle("Hide When No Folder Is Open", isOn: $settings.discordHideWhenNoFolder)
        SettingRow("Idle After", detail: "Switch to “Idle” when you're away from your Mac.") {
            Picker("", selection: $settings.discordIdleMinutes) {
                Text("Never").tag(0)
                ForEach([2, 5, 10, 15, 30], id: \.self) { Text("\($0) minutes").tag($0) }
            }
            .frame(width: 130)
        }
        SettingRow("Logo Asset Key", detail: "Name of the art asset uploaded to your Discord app.") {
            TextField("liquidcode", text: $settings.discordLargeImageKey)
                .textFieldStyle(.plain)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .glassEffect(.clear.interactive(), in: .capsule)
                .frame(width: 140)
        }
    }

    private var statusColor: Color {
        switch presence.status {
        case .connected: .green
        case .connecting: .yellow
        case .off: .gray
        default: .orange
        }
    }
}

/// A rough mock-up of how the activity looks on a Discord profile.
struct DiscordPreviewCard: View {
    let details: String
    let state: String

    var body: some View {
        HStack(spacing: 10) {
            AppIconView()
                .frame(width: 1024, height: 1024)
                .scaleEffect(44 / 1024)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("LiquidCode").font(.system(size: 12, weight: .semibold))
                Text(details).font(.system(size: 11.5))
                Text(state).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .padding(10)
        .frame(width: 280, alignment: .leading)
        .glassEffect(.regular.tint(Color(red: 0.35, green: 0.4, blue: 0.95).opacity(0.25)), in: .rect(cornerRadius: 12))
    }
}

struct DiscordStatusItem: View {
    @ObservedObject var presence = DiscordPresence.shared
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        Button { workspace.openSpecial(.settings) } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(presence.status.isConnected ? Color.green : Color.orange)
                    .frame(width: 6, height: 6)
                StatusItem(symbol: "person.2.wave.2", text: "Discord")
                    .padding(.leading, -8)
            }
            .padding(.leading, 8)
        }
        .buttonStyle(.plain)
        .glassEffect(.clear.interactive(), in: .capsule)
        .help("Discord Rich Presence: \(presence.status.label)")
    }
}
