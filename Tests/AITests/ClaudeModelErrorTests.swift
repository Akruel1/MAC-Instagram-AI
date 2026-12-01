import XCTest
@testable import AI
@testable import Core
@testable import Instagram

final class ClaudeModelErrorTests: XCTestCase {
    func testDefaultModelUsesSuggestedCurrentIDWithoutGuaranteeingAccess() {
        XCTAssertEqual(AppConfiguration().claudeDefaultModel, "claude-sonnet-5-5")
        XCTAssertEqual(try ModelCatalog.default.resolve(nil), "claude-sonnet-5-5")
        XCTAssertTrue(ModelCatalog.default.contains("claude-sonnet-5-5"))
        // Legacy ID remains a local hint only — not treated as confirmed for every key.
        XCTAssertTrue(ModelCatalog.default.contains("claude-sonnet-4-5-20250929"))
    }

    func testResolveDoesNotSilentlySubstituteUnknownPreferredModel() throws {
        let catalog = ModelCatalog.default
        // Preferred override is returned verbatim — API must reject if invalid.
        XCTAssertEqual(try catalog.resolve("claude-made-up-model"), "claude-made-up-model")
    }

    func testAnthropicNotFoundErrorIsExplicitAndDoesNotSuggestAutoSwitch() {
        let body = #"{"type":"error","error":{"type":"not_found_error","message":"model: claude-sonnet-4-5"}}"#
        let error = ErrorClassifier.classifyHTTP(status: 404, body: body)
        let text = error.localizedDescription
        XCTAssertTrue(text.localizedCaseInsensitiveContains("not found") || text.localizedCaseInsensitiveContains("Claude model"))
        XCTAssertTrue(text.localizedCaseInsensitiveContains("did not switch") || text.localizedCaseInsensitiveContains("automatically"))
    }

    func testClaudeClientSurfacesNotFoundWithoutRetryingAlternateModel() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let keychain = InMemoryKeychainStore()
        try keychain.setSecret("sk-test", account: KeychainAccount.anthropicAPIKey)
        let http = FixedStatusHTTPClient(
            status: 404,
            body: Data(#"{"type":"error","error":{"type":"not_found_error","message":"model: claude-sonnet-4-5"}}"#.utf8)
        )
        let client = ClaudeClient(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: keychain,
            http: http,
            retryPolicy: RetryPolicy(maxAttempts: 1)
        )
        do {
            _ = try await client.createMessage(
                model: "claude-sonnet-4-5",
                messages: [ClaudeMessage.user("hi")],
                tools: [],
                maxTokens: 16,
                system: nil
            )
            XCTFail("expected not found")
        } catch {
            let text = String(describing: error) + error.localizedDescription
            XCTAssertTrue(text.localizedCaseInsensitiveContains("not found") || text.localizedCaseInsensitiveContains("Claude"))
            XCTAssertFalse(text.localizedCaseInsensitiveContains("claude-sonnet-5-5"))
        }
    }

    func testListModelsParsesFixtureWithoutLiveCall() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let keychain = InMemoryKeychainStore()
        try keychain.setSecret("sk-test", account: KeychainAccount.anthropicAPIKey)
        let payload = Data(#"{"data":[{"id":"claude-sonnet-4-5-20250929","type":"model"},{"id":"claude-sonnet-5-5","type":"model"}]}"#.utf8)
        let http = FixedStatusHTTPClient(status: 200, body: payload)
        let client = ClaudeClient(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: keychain,
            http: http
        )
        let ids = try await client.listModelIDs()
        XCTAssertEqual(ids, ["claude-sonnet-4-5-20250929", "claude-sonnet-5-5"])
    }
}

private struct FixedStatusHTTPClient: HTTPClient {
    let status: Int
    let body: Data

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://api.anthropic.com")!,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (body, response)
    }
}
