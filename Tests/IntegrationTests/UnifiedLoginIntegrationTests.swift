import XCTest
@testable import BackendInterface
@testable import Core
@testable import Instagram

final class UnifiedLoginIntegrationTests: XCTestCase {
    func testRuntimePrefersUnifiedProfileOverLegacy() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ias-uni-\(UUID().uuidString)", isDirectory: true)
        let keychain = InMemoryKeychainStore()
        let profile = InstagramUnifiedLoginService.LinkedProfile(
            clientBusinessID: "biz",
            instagramAccountID: "ig42",
            username: "studio_admin",
            configID: InstagramUnifiedConfig.configurationID,
            credentialID: "cred",
            accounts: [InstagramAccountDTO(id: "ig42", username: "studio_admin")]
        )
        try keychain.setSecret("cred", account: KeychainAccount.unifiedCredentialID)
        try keychain.setSecret("secret", account: KeychainAccount.unifiedCredentialSecret)
        let data = try JSONEncoder().encode(profile)
        try keychain.setSecret(String(data: data, encoding: .utf8)!, account: KeychainAccount.unifiedAccountMeta)
        // Legacy token present but Unified should win for linked account display.
        try keychain.setSecret("LEGACY_TOKEN", account: KeychainAccount.instagramAccessToken)

        let runtime = try AppRuntime(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: keychain,
            approvalBroker: UIApprovalBroker()
        )
        XCTAssertTrue(runtime.features.instagramAuthenticated)
        let linked = await runtime.linkedInstagramAccount()
        XCTAssertEqual(linked.username, "studio_admin")
        XCTAssertEqual(linked.userID, "ig42")
        XCTAssertTrue(linked.note.localizedCaseInsensitiveContains("Unified"))
    }

    func testDisconnectClearsUnifiedAndLegacy() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ias-uni-\(UUID().uuidString)", isDirectory: true)
        let keychain = InMemoryKeychainStore()
        try keychain.setSecret("cred", account: KeychainAccount.unifiedCredentialID)
        try keychain.setSecret("secret", account: KeychainAccount.unifiedCredentialSecret)
        try keychain.setSecret("{}", account: KeychainAccount.unifiedAccountMeta)
        try keychain.setSecret("LEGACY", account: KeychainAccount.instagramAccessToken)
        let runtime = try AppRuntime(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: keychain,
            approvalBroker: UIApprovalBroker()
        )
        try await runtime.clearInstagramCredentials()
        XCTAssertFalse(runtime.features.instagramAuthenticated)
        XCTAssertNil(try keychain.getSecret(account: KeychainAccount.unifiedCredentialID))
        XCTAssertNil(try keychain.getSecret(account: KeychainAccount.instagramAccessToken))
    }

    func testSyncWithoutCredentialsIsHonest() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ias-uni-\(UUID().uuidString)", isDirectory: true)
        let runtime = try AppRuntime(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: InMemoryKeychainStore(),
            approvalBroker: UIApprovalBroker()
        )
        let result = await runtime.syncInstagramAnalytics(days: 7)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.note.contains("NOT LIVE VERIFIED") || result.note.localizedCaseInsensitiveContains("unavailable"))
    }
}
