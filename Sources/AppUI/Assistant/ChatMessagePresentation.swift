import Foundation
import BackendInterface

/// Presentation rules for assistant chat rows (testable without SwiftUI).
public enum ChatMessagePresentation: Sendable {
    public enum RowKind: String, Equatable, Sendable {
        case user
        case assistant
        case toolActivity
        case toolResult
    }

    public struct Row: Equatable, Identifiable, Sendable {
        public var id: String
        public var kind: RowKind
        public var text: String
        public var createdAt: Date

        public init(id: String, kind: RowKind, text: String, createdAt: Date) {
            self.id = id
            self.kind = kind
            self.text = text
            self.createdAt = createdAt
        }

        public var isUser: Bool { kind == .user }
        public var rendersMarkdown: Bool { kind == .assistant || kind == .user }
    }

    /// Filters empty completed bubbles and maps tool turns into compact non-empty rows.
    public static func rows(from messages: [ChatMessageDTO]) -> [Row] {
        messages.compactMap { message in
            let trimmed = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch message.role {
            case "user":
                guard !trimmed.isEmpty else { return nil }
                return Row(id: message.id, kind: .user, text: message.text, createdAt: message.createdAt)
            case "assistant":
                if !trimmed.isEmpty {
                    return Row(id: message.id, kind: .assistant, text: message.text, createdAt: message.createdAt)
                }
                // Tool-only assistant turns get a compact activity label — never an empty bubble.
                if let activity = message.toolSummary, !activity.isEmpty {
                    return Row(id: message.id, kind: .toolActivity, text: activity, createdAt: message.createdAt)
                }
                return nil
            case "tool":
                let body = trimmed.isEmpty ? (message.toolSummary ?? "") : message.text
                let final = body.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !final.isEmpty else { return nil }
                return Row(id: message.id, kind: .toolResult, text: final, createdAt: message.createdAt)
            default:
                guard !trimmed.isEmpty else { return nil }
                return Row(id: message.id, kind: .assistant, text: message.text, createdAt: message.createdAt)
            }
        }
    }

    public static func shouldPersistAssistantContent(text: String, hasToolUses: Bool) -> Bool {
        hasToolUses || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
