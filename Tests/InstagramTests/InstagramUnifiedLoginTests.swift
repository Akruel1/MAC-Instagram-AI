import XCTest
@testable import Instagram
@testable import Core

final class InstagramUnifiedLoginTests: XCTestCase {
    func testUnifiedConfigUsesFacebookDialogNotInstagramAuthorize() {
        XCTAssertEqual(InstagramUnifiedConfig.configurationID, "1696582119148070")
        XCTAssertEqual(InstagramUnifiedConfig.metaAppID, "29012597965101326")
        XCTAssertEqual(
            InstagramUnifiedConfig.redirectURI,
            "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/oauth/callback"
        )
        XCTAssertEqual(InstagramUnifiedConfig.loginDialogBaseURL.host, "www.facebook.com")
        XCTAssertNotEqual(InstagramUnifiedConfig.loginDialogBaseURL.host, "www.instagram.com")
        XCTAssertTrue(InstagramUnifiedConfig.graphBaseURL.absoluteString.contains("graph.facebook.com/v27.0"))
    }

    func testLegacyPublicConfigRemainsIsolated() {
        XCTAssertEqual(InstagramPublicConfig.redirectURI, "http://127.0.0.1:8765/oauth/callback")
        XCTAssertEqual(InstagramPublicConfig.authorizeURL.host, "www.instagram.com")
    }

    func testUnifiedAuthorizePersistsCredentialNotSuat() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let keychain = InMemoryKeychainStore()
        let sessionID = "sess1"
        let http = UnifiedRoutingHTTPClient { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            if method == "POST" && path.hasSuffix("/v1/unified/session") {
                return (Data("""
                {"session_id":"\(sessionID)","state":"state1","client_proof":"proof1","login_url":"https://www.facebook.com/dialog/oauth?client_id=1&config_id=1696582119148070&state=state1","config_id":"1696582119148070","expires_at":9999999999}
                """.utf8), 200)
            }
            if method == "GET" && path.hasSuffix("/v1/unified/session/\(sessionID)") {
                return (Data("""
                {"session_id":"\(sessionID)","status":"authorized","client_business_id":"biz","config_id":"1696582119148070","instagram_accounts":[{"id":"ig99","username":"admin_ig"}],"selected_instagram_account_id":"ig99"}
                """.utf8), 200)
            }
            if method == "POST" && path.hasSuffix("/complete") {
                return (Data("""
                {"session_id":"\(sessionID)","status":"credential_issued","client_business_id":"biz","config_id":"1696582119148070","instagram_accounts":[{"id":"ig99","username":"admin_ig"}],"selected_instagram_account_id":"ig99","credential_id":"cred1","credential_secret":"secret1"}
                """.utf8), 200)
            }
            return (Data(#"{"error":"no_route"}"#.utf8), 404)
        }
        let service = InstagramUnifiedLoginService(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: keychain,
            http: http,
            pollIntervalNanoseconds: 1_000_000,
            pollTimeoutNanoseconds: 2_000_000_000
        )
        let profile = try await service.authorizeInteractively(openURL: { _ in })
        XCTAssertEqual(profile.username, "admin_ig")
        XCTAssertEqual(profile.instagramAccountID, "ig99")
        XCTAssertEqual(try keychain.getSecret(account: KeychainAccount.unifiedCredentialID), "cred1")
        XCTAssertEqual(try keychain.getSecret(account: KeychainAccount.unifiedCredentialSecret), "secret1")
        XCTAssertNil(try keychain.getSecret(account: KeychainAccount.instagramAccessToken))
        let meta = try keychain.getSecret(account: KeychainAccount.unifiedAccountMeta) ?? ""
        XCTAssertFalse(meta.contains("SUAT"))
        XCTAssertFalse(meta.localizedCaseInsensitiveContains("access_token"))
    }

    func testUnifiedDeniedSessionSurfacesError() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let http = UnifiedRoutingHTTPClient { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST" && path.hasSuffix("/v1/unified/session") {
                return (Data(#"{"session_id":"s","state":"st","client_proof":"p","login_url":"https://www.facebook.com/dialog/oauth?config_id=1","expires_at":9999999999}"#.utf8), 200)
            }
            if request.httpMethod == "GET" {
                return (Data(#"{"session_id":"s","status":"denied","error":"user denied"}"#.utf8), 200)
            }
            return (Data(#"{"error":"no"}"#.utf8), 404)
        }
        let service = InstagramUnifiedLoginService(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: InMemoryKeychainStore(),
            http: http,
            pollIntervalNanoseconds: 1_000_000,
            pollTimeoutNanoseconds: 1_000_000_000
        )
        do {
            _ = try await service.authorizeInteractively(openURL: { _ in })
            XCTFail("expected denial")
        } catch {
            XCTAssertTrue(String(describing: error).localizedCaseInsensitiveContains("denied"))
        }
    }

    func testUnifiedClearRemovesCredentials() async throws {
        let keychain = InMemoryKeychainStore()
        try keychain.setSecret("c", account: KeychainAccount.unifiedCredentialID)
        try keychain.setSecret("s", account: KeychainAccount.unifiedCredentialSecret)
        try keychain.setSecret("{}", account: KeychainAccount.unifiedAccountMeta)
        let service = InstagramUnifiedLoginService(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            keychain: keychain,
            http: FixtureHTTPClient(handlers: [
                "disconnect": (Data(#"{"revoked":true}"#.utf8), 200)
            ])
        )
        try await service.clearCredentials()
        XCTAssertNil(try keychain.getSecret(account: KeychainAccount.unifiedCredentialID))
        XCTAssertNil(try keychain.getSecret(account: KeychainAccount.unifiedCredentialSecret))
    }

    func testProxyClientRejectsMissingCredential() async {
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(),
            http: FixtureHTTPClient(),
            credentialProvider: {
                throw AppError.authentication("missing")
            },
            defaultAccountIDProvider: { "ig1" }
        )
        do {
            _ = try await client.fetchMedia()
            XCTFail("expected auth failure")
        } catch {
            XCTAssertTrue(String(describing: error).localizedCaseInsensitiveContains("missing")
                          || String(describing: error).localizedCaseInsensitiveContains("auth"))
        }
    }
}

private struct UnifiedRoutingHTTPClient: HTTPClient {
    let router: @Sendable (URLRequest) -> (Data, Int)

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let (payload, status) = router(request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (payload, response)
    }
}
