import XCTest
@testable import Instagram
@testable import Core

final class InstagramOAuthFlowTests: XCTestCase {
    func testAuthorizeURLUsesPublicAppIDAndInstagramHost() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let config = AppConfiguration(
            applicationSupportDirectory: dir,
            instagramTokenExchangeURL: URL(string: "https://exchange.example/v1/instagram/exchange")
        )
        let oauth = InstagramOAuthService(configuration: config, keychain: InMemoryKeychainStore())
        let (url, session) = try await oauth.beginAuthorization()
        XCTAssertEqual(url.host, "www.instagram.com")
        XCTAssertTrue(url.absoluteString.contains("client_id=\(InstagramPublicConfig.appID)"))
        XCTAssertTrue(url.absoluteString.contains("response_type=code"))
        XCTAssertTrue(url.absoluteString.contains("instagram_business_basic"))
        XCTAssertTrue(url.absoluteString.contains("instagram_business_manage_insights"))
        XCTAssertFalse(url.absoluteString.contains("code_challenge"), "PKCE is not part of documented Instagram Login")
        XCTAssertFalse(session.state.isEmpty)
    }

    func testExpiredAuthorizationCodeSurfacesExchangeError() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exchangeURL = URL(string: "https://exchange.example/v1/instagram/exchange")!
        let http = FixtureHTTPClient(handlers: [
            "exchange": (Data(#"{"error":"token_exchange_failed","detail":"code expired"}"#.utf8), 400)
        ])
        let oauth = InstagramOAuthService(
            configuration: AppConfiguration(applicationSupportDirectory: dir, instagramTokenExchangeURL: exchangeURL),
            keychain: InMemoryKeychainStore(),
            http: http
        )
        let (_, session) = try await oauth.beginAuthorization()
        do {
            _ = try await oauth.completeWithCode("stale-code", expectedState: session.state)
            XCTFail("Expected exchange failure")
        } catch {
            XCTAssertFalse(String(describing: error).isEmpty)
        }
    }

    func testTokenIsolationAcrossKeychains() async throws {
        let dirA = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let dirB = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exchangeURL = URL(string: "https://exchange.example/v1/instagram/exchange")!
        let payload = Data(#"{"access_token":"USER_A_TOKEN","user_id":"1","permissions":["instagram_business_basic"],"expires_in":3600}"#.utf8)
        let keyA = InMemoryKeychainStore()
        let keyB = InMemoryKeychainStore()
        let oauthA = InstagramOAuthService(
            configuration: AppConfiguration(applicationSupportDirectory: dirA, instagramTokenExchangeURL: exchangeURL),
            keychain: keyA,
            http: FixtureHTTPClient(handlers: ["exchange": (payload, 200)])
        )
        let (_, session) = try await oauthA.beginAuthorization()
        _ = try await oauthA.completeWithCode("code-a", expectedState: session.state)
        XCTAssertEqual(try keyA.getSecret(account: KeychainAccount.instagramAccessToken), "USER_A_TOKEN")
        XCTAssertNil(try keyB.getSecret(account: KeychainAccount.instagramAccessToken))
        let oauthB = InstagramOAuthService(
            configuration: AppConfiguration(applicationSupportDirectory: dirB, instagramTokenExchangeURL: exchangeURL),
            keychain: keyB
        )
        let other = try await oauthB.storedToken()
        XCTAssertNil(other)
    }

    func testInvalidStateRejected() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let config = AppConfiguration(
            applicationSupportDirectory: dir,
            instagramTokenExchangeURL: URL(string: "https://exchange.example/v1/instagram/exchange")
        )
        let oauth = InstagramOAuthService(configuration: config, keychain: InMemoryKeychainStore())
        _ = try await oauth.beginAuthorization()
        do {
            _ = try await oauth.completeWithCode("abc", expectedState: "wrong-state")
            XCTFail("Expected invalid state")
        } catch {
            XCTAssertTrue(String(describing: error).localizedCaseInsensitiveContains("state"))
        }
    }

    func testUserDeniedCallback() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let config = AppConfiguration(
            applicationSupportDirectory: dir,
            instagramTokenExchangeURL: URL(string: "https://exchange.example/v1/instagram/exchange")
        )
        let oauth = InstagramOAuthService(configuration: config, keychain: InMemoryKeychainStore())
        let (_, session) = try await oauth.beginAuthorization()
        let callback = URL(string: "http://127.0.0.1:8765/oauth/callback?error=access_denied&error_reason=user_denied&error_description=The+user+denied+your+request&state=\(session.state)")!
        do {
            _ = try await oauth.completeAuthorization(callbackURL: callback)
            XCTFail("Expected denial error")
        } catch {
            XCTAssertTrue(String(describing: error).localizedCaseInsensitiveContains("denied"))
        }
    }

    func testExchangePersistsTokenViaFixtureBackend() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exchangeURL = URL(string: "https://exchange.example/v1/instagram/exchange")!
        let payload = """
        {"access_token":"IG_TEST_TOKEN","user_id":"42","permissions":["instagram_business_basic"],"expires_in":5184000,"token_type":"bearer"}
        """.data(using: .utf8)!
        let http = FixtureHTTPClient(handlers: [
            "exchange": (payload, 200)
        ])
        let keychain = InMemoryKeychainStore()
        let config = AppConfiguration(
            applicationSupportDirectory: dir,
            instagramTokenExchangeURL: exchangeURL
        )
        let oauth = InstagramOAuthService(configuration: config, keychain: keychain, http: http)
        let (_, session) = try await oauth.beginAuthorization()
        let callback = URL(string: "http://127.0.0.1:8765/oauth/callback?code=AUTHCODE&state=\(session.state)")!
        let token = try await oauth.completeAuthorization(callbackURL: callback)
        XCTAssertEqual(token.accessToken, "IG_TEST_TOKEN")
        XCTAssertEqual(token.userID, "42")
        XCTAssertEqual(token.permissions, ["instagram_business_basic"])
        XCTAssertEqual(try keychain.getSecret(account: KeychainAccount.instagramAccessToken), "IG_TEST_TOKEN")
        XCTAssertNil(try keychain.getSecret(account: KeychainAccount.metaAppSecret), "App Secret must never be stored from this flow")
    }

    func testDisconnectClearsTokens() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let keychain = InMemoryKeychainStore()
        try keychain.setSecret("tok", account: KeychainAccount.instagramAccessToken)
        try keychain.setSecret("{}", account: KeychainAccount.instagramAccessToken + ".meta")
        let oauth = InstagramOAuthService(
            configuration: AppConfiguration(applicationSupportDirectory: dir),
            keychain: keychain
        )
        try await oauth.clearTokens()
        XCTAssertNil(try keychain.getSecret(account: KeychainAccount.instagramAccessToken))
    }

    func testExpiredTokenDetection() {
        let expired = InstagramTokenSet(
            accessToken: "x",
            expiresIn: 10,
            obtainedAt: Date().addingTimeInterval(-120)
        )
        XCTAssertTrue(expired.isExpired)
        let fresh = InstagramTokenSet(accessToken: "x", expiresIn: 3600, obtainedAt: Date())
        XCTAssertFalse(fresh.isExpired)
    }

    func testPublicAppIDConstant() {
        XCTAssertEqual(InstagramPublicConfig.appID, "29012597965101326")
        XCTAssertEqual(InstagramPublicConfig.redirectURI, "http://127.0.0.1:8765/oauth/callback")
    }
}

private actor ControlledOAuthListener: OAuthCallbackListening {
    enum Outcome {
        case readyThenDenied
        case startupFailure
        case cancelled
        case timedOut
    }

    private let outcome: Outcome
    private var readyObserved = false
    private var cancelObserved = false

    init(_ outcome: Outcome) {
        self.outcome = outcome
    }

    func start(
        port: UInt16,
        path: String,
        expectedState: String,
        onReady: @escaping @Sendable () -> Void
    ) async throws -> OAuthLoopbackCallback {
        switch outcome {
        case .readyThenDenied:
            XCTAssertEqual(port, 8765)
            XCTAssertEqual(path, "/oauth/callback")
            XCTAssertFalse(readyObserved)
            readyObserved = true
            onReady()
            return OAuthLoopbackCallback(
                url: URL(string: "http://127.0.0.1:8765/oauth/callback")!,
                code: nil,
                state: expectedState,
                error: "access_denied",
                errorDescription: "User denied"
            )
        case .startupFailure:
            throw AppError.network("listener startup failed")
        case .cancelled:
            throw AppError.cancelled
        case .timedOut:
            throw AppError.network("OAuth callback timed out")
        }
    }

    func cancel() async {
        cancelObserved = true
    }

    func didBecomeReady() -> Bool { readyObserved }
    func wasCancelled() -> Bool { cancelObserved }
}

extension InstagramOAuthFlowTests {
    func testBrowserOpensOnlyAfterCallbackListenerReadiness() async throws {
        let listener = ControlledOAuthListener(.readyThenDenied)
        let service = InstagramOAuthService(
            configuration: AppConfiguration(),
            keychain: InMemoryKeychainStore(),
            loopback: listener
        )
        let opened = LockedFlag()
        do {
            _ = try await service.authorizeInteractively { _ in opened.set() }
            XCTFail("Expected user denial")
        } catch {
            XCTAssertTrue(String(describing: error).localizedCaseInsensitiveContains("denied"))
        }
        let didBecomeReady = await listener.didBecomeReady()
        XCTAssertTrue(didBecomeReady)
        XCTAssertTrue(opened.value)
    }

    func testBrowserDoesNotOpenWhenListenerStartupFails() async throws {
        try await assertBrowserRemainsClosed(for: .startupFailure)
    }

    func testBrowserDoesNotOpenWhenListenerIsCancelled() async throws {
        try await assertBrowserRemainsClosed(for: .cancelled)
    }

    func testBrowserDoesNotOpenWhenCallbackTimesOut() async throws {
        try await assertBrowserRemainsClosed(for: .timedOut)
    }

    private func assertBrowserRemainsClosed(for outcome: ControlledOAuthListener.Outcome) async throws {
        let listener = ControlledOAuthListener(outcome)
        let service = InstagramOAuthService(
            configuration: AppConfiguration(),
            keychain: InMemoryKeychainStore(),
            loopback: listener
        )
        let opened = LockedFlag()
        do {
            _ = try await service.authorizeInteractively { _ in opened.set() }
            XCTFail("Expected listener failure")
        } catch {
            XCTAssertFalse(String(describing: error).isEmpty)
        }
        XCTAssertFalse(opened.value)
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var valueStorage = false
    var value: Bool {
        lock.lock(); defer { lock.unlock() }
        return valueStorage
    }
    func set() {
        lock.lock(); defer { lock.unlock() }
        valueStorage = true
    }
}
