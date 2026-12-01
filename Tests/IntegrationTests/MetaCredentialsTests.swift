import XCTest
@testable import BackendInterface
@testable import Core

final class MetaCredentialsTests: XCTestCase {
    func testSharedAppIDIsPublicAndExchangeGateIsSeparate() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ias-meta-\(UUID().uuidString)", isDirectory: true)
        let runtime = try AppRuntime(
            configuration: AppConfiguration(applicationSupportDirectory: dir, instagramTokenExchangeURL: nil),
            keychain: InMemoryKeychainStore(),
            approvalBroker: UIApprovalBroker()
        )
        XCTAssertEqual(runtime.configuration.metaAppID, InstagramPublicConfig.appID)
        // Bundled Unified/legacy exchange URL makes Meta connectivity "configured" without env override.
        XCTAssertEqual(
            runtime.features.metaAppConfigured,
            InstagramPublicConfig.bundledTokenExchangeURL != nil
        )
        XCTAssertEqual(InstagramUnifiedConfig.configurationID, "1696582119148070")
    }
}
