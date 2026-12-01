import XCTest
@testable import BackendInterface
@testable import Core
@testable import Instagram

final class InstagramOAuthIntegrationTests: XCTestCase {
    func testSyncRefusesWithoutInsightsPermission() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ias-oauth-\(UUID().uuidString)", isDirectory: true)
        let keychain = InMemoryKeychainStore()
        let token = InstagramTokenSet(
            accessToken: "tok",
            expiresIn: 3600,
            userID: "99",
            username: "demo",
            permissions: ["instagram_business_basic"]
        )
        try keychain.setSecret(token.accessToken, account: KeychainAccount.instagramAccessToken)
        var meta = token
        meta.accessToken = ""
        let metaData = try JSONEncoder().encode(meta)
        try keychain.setSecret(String(data: metaData, encoding: .utf8)!, account: KeychainAccount.instagramAccessToken + ".meta")

        let runtime = try AppRuntime(
            configuration: AppConfiguration(
                applicationSupportDirectory: dir,
                instagramTokenExchangeURL: URL(string: "https://exchange.example/v1/instagram/exchange")
            ),
            keychain: keychain,
            approvalBroker: UIApprovalBroker()
        )
        let result = await runtime.syncInstagramAnalytics(days: 7)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.note.localizedCaseInsensitiveContains("insights") || result.note.localizedCaseInsensitiveContains("permission"))
    }

    func testDisconnectClearsRuntimeAuthFlag() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ias-oauth-\(UUID().uuidString)", isDirectory: true)
        let keychain = InMemoryKeychainStore()
        try keychain.setSecret("tok", account: KeychainAccount.instagramAccessToken)
        let runtime = try AppRuntime(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: keychain,
            approvalBroker: UIApprovalBroker()
        )
        XCTAssertTrue(runtime.features.instagramAuthenticated)
        try await runtime.clearInstagramCredentials()
        XCTAssertFalse(runtime.features.instagramAuthenticated)
        let linked = await runtime.linkedInstagramAccount()
        XCTAssertFalse(linked.authenticated)
    }
}
