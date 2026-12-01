import XCTest
@testable import AI
@testable import Core
@testable import Persistence
@testable import MCP

final class ClaudeModelSelectionTests: XCTestCase {
    func testDefaultModelIsNotHardGuaranteedLegacySonnet45() {
        XCTAssertEqual(AppConfiguration().claudeDefaultModel, "claude-sonnet-5-5")
        XCTAssertEqual(try ModelCatalog.default.resolve(nil), "claude-sonnet-5-5")
    }

    func testConfirmedCatalogPrefersRemoteIntersection() {
        let remote = ["claude-sonnet-5-5", "claude-opus-4-6", "claude-made-up"]
        let confirmed = ModelCatalog.default.confirmed(fromRemote: remote)
        XCTAssertEqual(confirmed, ["claude-sonnet-5-5"])
    }

    func testConfirmedCatalogFallsBackToFullRemoteWhenNoOverlap() {
        let remote = ["claude-special-key-model"]
        XCTAssertEqual(ModelCatalog.default.confirmed(fromRemote: remote), remote)
    }

    func testConversationModelUpdatePreservesMessages() throws {
        let db = try DatabaseManager.inMemory()
        let conversations = ConversationRepository(db: db)
        let conversation = ConversationRecord(title: "Keep me", model: "claude-sonnet-4-5-20250929")
        try conversations.create(conversation)
        try conversations.appendMessage(
            MessageRecord(
                conversationId: conversation.id,
                role: "user",
                contentJSON: "[{\"type\":\"text\",\"text\":\"hello\"}]"
            )
        )
        try conversations.updateModel(conversationId: conversation.id, model: "claude-sonnet-5-5")
        let loaded = try conversations.get(id: conversation.id)
        XCTAssertEqual(loaded?.model, "claude-sonnet-5-5")
        XCTAssertEqual(try conversations.messages(conversationId: conversation.id).count, 1)
    }

    func testOrchestratorRejectsUnavailableConversationModelWithoutAutoSwitch() async throws {
        let db = try DatabaseManager.inMemory()
        let conversations = ConversationRepository(db: db)
        let audit = AuditLogRepository(db: db)
        let existing = ConversationRecord(title: "Old", model: "claude-sonnet-4-5-20250929")
        try conversations.create(existing)

        let fixture = FixtureClaudeClient(
            nextResponse: ClaudeResponse(
                id: "1",
                model: "claude-sonnet-5-5",
                role: "assistant",
                content: [.text("hi")],
                stopReason: "end_turn",
                usage: ClaudeUsage(inputTokens: 1, outputTokens: 1)
            )
        )
        let orchestrator = AIOrchestrator(
            client: fixture,
            conversations: conversations,
            audit: audit,
            permissionGate: ToolPermissionGate(
                policy: ToolPermissionPolicy(allowedRoots: [FileManager.default.temporaryDirectory]),
                approvalBroker: DenyByDefaultApprovalBroker()
            ),
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            remoteModelIDsProvider: { ["claude-sonnet-5-5"] }
        )

        do {
            _ = try await orchestrator.handleUserMessage(
                conversationId: existing.id,
                text: "hello"
            )
            XCTFail("expected unavailable model error")
        } catch let error as AppError {
            let text = error.localizedDescription
            XCTAssertTrue(text.localizedCaseInsensitiveContains("not available") || text.localizedCaseInsensitiveContains("not found"))
            XCTAssertTrue(text.localizedCaseInsensitiveContains("automatically") || text.localizedCaseInsensitiveContains("History"))
            XCTAssertFalse(text.localizedCaseInsensitiveContains("switched to claude-sonnet-5-5"))
        }

        XCTAssertEqual(try conversations.messages(conversationId: existing.id).count, 0)
        XCTAssertEqual(try conversations.get(id: existing.id)?.model, "claude-sonnet-4-5-20250929")
    }

    func testOrchestratorUsesConversationModelWhenConfirmed() async throws {
        let db = try DatabaseManager.inMemory()
        let conversations = ConversationRepository(db: db)
        let audit = AuditLogRepository(db: db)
        let existing = ConversationRecord(title: "Ok", model: "claude-sonnet-5-5")
        try conversations.create(existing)

        let fixture = FixtureClaudeClient(
            nextResponse: ClaudeResponse(
                id: "1",
                model: "claude-sonnet-5-5",
                role: "assistant",
                content: [.text("ok")],
                stopReason: "end_turn",
                usage: ClaudeUsage(inputTokens: 1, outputTokens: 1)
            )
        )
        let orchestrator = AIOrchestrator(
            client: fixture,
            conversations: conversations,
            audit: audit,
            permissionGate: ToolPermissionGate(
                policy: ToolPermissionPolicy(allowedRoots: [FileManager.default.temporaryDirectory]),
                approvalBroker: DenyByDefaultApprovalBroker()
            ),
            configuration: AppConfiguration(
                applicationSupportDirectory: FileManager.default.temporaryDirectory,
                claudeDefaultModel: "claude-sonnet-5-5"
            ),
            remoteModelIDsProvider: { ["claude-sonnet-5-5"] }
        )
        let result = try await orchestrator.handleUserMessage(conversationId: existing.id, text: "ping")
        XCTAssertEqual(result.assistantText, "ok")
        XCTAssertEqual(try conversations.get(id: existing.id)?.model, "claude-sonnet-5-5")
    }

    func testEmptyRemoteCatalogSurfacesIncomplete() async throws {
        let db = try DatabaseManager.inMemory()
        let conversations = ConversationRepository(db: db)
        let audit = AuditLogRepository(db: db)
        let orchestrator = AIOrchestrator(
            client: FixtureClaudeClient(
                nextResponse: ClaudeResponse(
                    id: "1",
                    model: "x",
                    role: "assistant",
                    content: [.text("x")],
                    stopReason: "end_turn",
                    usage: nil
                )
            ),
            conversations: conversations,
            audit: audit,
            permissionGate: ToolPermissionGate(
                policy: ToolPermissionPolicy(allowedRoots: [FileManager.default.temporaryDirectory]),
                approvalBroker: DenyByDefaultApprovalBroker()
            ),
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            remoteModelIDsProvider: { [] }
        )
        do {
            _ = try await orchestrator.handleUserMessage(conversationId: nil, text: "hi")
            XCTFail("expected empty catalog error")
        } catch let error as AppError {
            XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("empty"))
        }
    }
}
