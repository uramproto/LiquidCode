import SwiftUI

enum ToolStatus: Equatable {
    case running, done, failed, awaitingApproval, denied
}

@MainActor
final class ToolActivity: ObservableObject, Identifiable {
    let id: String
    let name: String
    @Published var summary: String
    @Published var detail: String
    @Published var result: String = ""
    @Published var status: ToolStatus = .running

    init(id: String, name: String, summary: String, detail: String) {
        self.id = id
        self.name = name
        self.summary = summary
        self.detail = detail
    }

    var symbol: String {
        switch name.lowercased() {
        case "read", "read_file": "doc.text.magnifyingglass"
        case "write", "write_file": "square.and.pencil"
        case "edit", "edit_file", "multiedit": "pencil.line"
        case "bash", "run_command": "terminal"
        case "grep", "search_files", "glob": "magnifyingglass"
        case "ls", "list_directory": "folder"
        case "webfetch", "websearch": "globe"
        case "todowrite": "checklist"
        case "task", "agent": "person.2"
        default: "wrench.and.screwdriver"
        }
    }
}

enum ChatBlockKind {
    case text
    case thinking
    case tool(ToolActivity)
    case error
    case notice
}

@MainActor
final class ChatBlock: ObservableObject, Identifiable {
    let id = UUID()
    let kind: ChatBlockKind
    @Published var text: String

    init(_ kind: ChatBlockKind, text: String = "") {
        self.kind = kind
        self.text = text
    }
}

@MainActor
final class ChatMessage: ObservableObject, Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    @Published var blocks: [ChatBlock] = []
    @Published var isStreaming = false
    let contextLabel: String?

    init(role: Role, text: String? = nil, contextLabel: String? = nil) {
        self.role = role
        self.contextLabel = contextLabel
        if let text { blocks = [ChatBlock(.text, text: text)] }
    }

    @discardableResult
    func append(_ kind: ChatBlockKind, _ text: String = "") -> ChatBlock {
        let b = ChatBlock(kind, text: text)
        blocks.append(b)
        return b
    }

    var plainText: String {
        blocks.compactMap { if case .text = $0.kind { return $0.text } else { return nil } }.joined(separator: "\n\n")
    }
}

struct ApprovalRequest: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let category: String // "edit" or "command"
    let respond: (ApprovalDecision) -> Void
}

enum ApprovalDecision {
    case allow, allowAlways, deny
}

struct ClaudeModelOption: Identifiable, Hashable {
    let id: String
    let label: String
    static let all: [ClaudeModelOption] = [
        .init(id: "claude-opus-5-5", label: "Opus 5.5"),
        .init(id: "claude-sonnet-5-5", label: "Sonnet 5.5"),
        .init(id: "claude-haiku-5-5", label: "Haiku 5.5"),
        .init(id: "claude-fable-5-1", label: "Fable 5.1"),
    ]
    static func label(for id: String) -> String { all.first { $0.id == id }?.label ?? id }
}
