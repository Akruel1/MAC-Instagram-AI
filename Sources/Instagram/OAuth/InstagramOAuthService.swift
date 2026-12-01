import Foundation
import Core

public struct OAuthSession: Sendable, Equatable, Codable {
    public var state: String
    public var createdAt: Date

    public init(state: String, createdAt: Date = Date()) {
        self.state = state
        self.createdAt = createdAt
    }
}

public struct InstagramTokenSet: Sendable, Equatable, Codable {
    public var accessToken: String
    public var tokenType: String?
    public var expiresIn: TimeInterval?
    public var obtainedAt: Date
    public var userID: String?
    public var username: String?
    public var permissions: [String]

    public init(
        accessToken: String,
        tokenType: String? = "bearer",
        expiresIn: TimeInterval? = nil,
        obtainedAt: Date = Date(),
        userID: String? = nil,
        username: String? = nil,
        permissions: [String] = []
    ) {
        self.accessToken = accessToken
        self.tokenType = tokenType
        self.expiresIn = expiresIn
        self.obtainedAt = obtainedAt
        self.userID = userID
        self.username = username
        self.permissions = permissions
    }

    public var isExpired: Bool {
        guard let expiresIn else { return false }
        return Date() >= obtainedAt.addingTimeInterval(expiresIn - 60)
    }
}

public protocol HTTPClient: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

public struct FixtureHTTPClient: HTTPClient {
    public var handlers: [String: (Data, Int)]

    public init(handlers: [String: (Data, Int)] = [:]) {
        self.handlers = handlers
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let path = request.url?.path ?? ""
        let hostPath = (request.url?.host ?? "") + path
        let ranked = handlers
            .map { entry -> (score: Int, payload: (Data, Int))? in
                let key = entry.key
                if path == "/\(key)" || path.hasSuffix("/\(key)") || hostPath.contains(key) {
                    return (key.count + 100, entry.value)
                }
                if path.split(separator: "/").map(String.init).contains(key) {
                    return (key.count + 50, entry.value)
                }
                return nil
            }
            .compactMap { $0 }
            .sorted { $0.score > $1.score }
        guard let match = ranked.first?.payload else {
            throw AppError.network("No fixture for \(request.url?.absoluteString ?? "")")
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: match.1,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (match.0, response)
    }
}

public actor InstagramOAuthService {
    private let configuration: AppConfiguration
    private let keychain: KeychainStore
    private let http: HTTPClient
    private var pending: OAuthSession?
    private let loopback: any OAuthCallbackListening

    public init(
        configuration: AppConfiguration,
        keychain: KeychainStore,
        http: HTTPClient = URLSessionHTTPClient(),
        loopback: any OAuthCallbackListening = OAuthLoopbackServer()
    ) {
        self.configuration = configuration
        self.keychain = keychain
        self.http = http
        self.loopback = loopback
    }

    /// Builds the Instagram Login authorize URL. App Secret is never used here.
    public func beginAuthorization(
        scopes: [String] = InstagramPublicConfig.connectScopes
    ) throws -> (url: URL, session: OAuthSession) {
        let state = Self.randomURLSafe(32)
        let session = OAuthSession(state: state)
        pending = session

        var components = URLComponents(url: InstagramPublicConfig.authorizeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: InstagramPublicConfig.appID),
            URLQueryItem(name: "redirect_uri", value: configuration.metaRedirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: ",")),
            URLQueryItem(name: "state", value: state)
        ]
        guard let url = components.url else {
            throw AppError.configuration("Failed to build OAuth URL")
        }
        return (url, session)
    }

    /// Full desktop flow: loopback listen → browser authorize → server-side code exchange → Keychain.
    public func authorizeInteractively(openURL: @escaping @Sendable (URL) -> Void) async throws -> InstagramTokenSet {
        let (url, session) = try beginAuthorization()
        let callback: OAuthLoopbackServer.Callback
        do {
            callback = try await loopback.start(
                port: 8765,
                path: "/oauth/callback",
                expectedState: session.state,
                onReady: { openURL(url) }
            )
        } catch {
            pending = nil
            throw error
        }

        if let error = callback.error {
            pending = nil
            if error == "access_denied" {
                throw AppError.authentication(callback.errorDescription ?? "Instagram authorization was denied.")
            }
            throw AppError.authentication(callback.errorDescription ?? error)
        }
        guard let code = callback.code, !code.isEmpty else {
            pending = nil
            throw AppError.authentication("Missing authorization code")
        }
        guard let state = callback.state, state == session.state else {
            pending = nil
            throw AppError.authentication("Invalid OAuth state")
        }

        return try await exchangeAuthorizationCode(code)
    }

    public func completeAuthorization(callbackURL: URL) async throws -> InstagramTokenSet {
        guard let pending else {
            throw AppError.authentication("No pending OAuth session")
        }
        let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)
        let items = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).compactMap { item -> (String, String)? in
            guard let value = item.value else { return nil }
            return (item.name, value)
        })
        guard let state = items["state"], state == pending.state else {
            throw AppError.authentication("Invalid OAuth state")
        }
        if let error = items["error"] {
            self.pending = nil
            throw AppError.authentication(items["error_description"]?.replacingOccurrences(of: "+", with: " ") ?? error)
        }
        var code = items["code"]
        if let raw = code, raw.hasSuffix("#_") { code = String(raw.dropLast(2)) }
        guard let code, !code.isEmpty else {
            throw AppError.authentication("Missing authorization code")
        }
        return try await exchangeAuthorizationCode(code)
    }

    public func completeWithCode(_ code: String, expectedState: String) async throws -> InstagramTokenSet {
        guard let pending, pending.state == expectedState else {
            throw AppError.authentication("Invalid OAuth state")
        }
        return try await exchangeAuthorizationCode(code)
    }

    public func storedToken() throws -> InstagramTokenSet? {
        guard let token = try keychain.getSecret(account: KeychainAccount.instagramAccessToken) else {
            return nil
        }
        let metaJSON = try keychain.getSecret(account: KeychainAccount.instagramAccessToken + ".meta")
        if let metaJSON, let data = metaJSON.data(using: .utf8),
           var decoded = try? JSONDecoder().decode(InstagramTokenSet.self, from: data) {
            decoded.accessToken = token
            return decoded
        }
        return InstagramTokenSet(accessToken: token)
    }

    public func updateStoredProfile(userID: String?, username: String?, permissions: [String]?) throws {
        guard var token = try storedToken() else { return }
        if let userID { token.userID = userID }
        if let username { token.username = username }
        if let permissions { token.permissions = permissions }
        try persist(token)
    }

    public func clearTokens() async throws {
        try keychain.deleteSecret(account: KeychainAccount.instagramAccessToken)
        try keychain.deleteSecret(account: KeychainAccount.instagramAccessToken + ".meta")
        try keychain.deleteSecret(account: KeychainAccount.instagramRefreshToken)
        // Remove legacy per-developer Meta credentials if present.
        try keychain.deleteSecret(account: KeychainAccount.metaAppID)
        try keychain.deleteSecret(account: KeychainAccount.metaAppSecret)
        pending = nil
        await loopback.cancel()
    }

    /// Refresh does not require App Secret (Meta `ig_refresh_token`).
    public func refreshLongLivedTokenIfNeeded() async throws -> InstagramTokenSet? {
        guard var token = try storedToken(), !token.accessToken.isEmpty else { return nil }
        if !token.isExpired { return token }

        var components = URLComponents(url: InstagramPublicConfig.refreshTokenURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "grant_type", value: "ig_refresh_token"),
            URLQueryItem(name: "access_token", value: token.accessToken)
        ]
        guard let url = components.url else { return nil }
        let (data, response) = try await http.data(for: URLRequest(url: url))
        guard let httpResponse = response as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
            return nil
        }
        struct Refresh: Decodable {
            let access_token: String
            let token_type: String?
            let expires_in: TimeInterval?
        }
        let decoded = try JSONDecoder().decode(Refresh.self, from: data)
        token.accessToken = decoded.access_token
        token.tokenType = decoded.token_type ?? token.tokenType
        token.expiresIn = decoded.expires_in
        token.obtainedAt = Date()
        try persist(token)
        return token
    }

    private func exchangeAuthorizationCode(_ code: String) async throws -> InstagramTokenSet {
        guard let exchangeURL = configuration.instagramTokenExchangeURL else {
            throw AppError.configuration(
                "Instagram token exchange service is not configured. Deploy Services/InstagramTokenExchange and set INSTAGRAM_TOKEN_EXCHANGE_URL."
            )
        }
        let client = InstagramTokenExchangeClient(baseURL: exchangeURL, http: http)
        let result = try await client.exchange(code: code, redirectURI: configuration.metaRedirectURI)
        let tokenSet = InstagramTokenSet(
            accessToken: result.accessToken,
            tokenType: result.tokenType ?? "bearer",
            expiresIn: result.expiresIn,
            userID: result.userID,
            permissions: result.permissions
        )
        try persist(tokenSet)
        pending = nil
        return tokenSet
    }

    private func persist(_ tokenSet: InstagramTokenSet) throws {
        try keychain.setSecret(tokenSet.accessToken, account: KeychainAccount.instagramAccessToken)
        var meta = tokenSet
        meta.accessToken = ""
        let data = try JSONEncoder().encode(meta)
        if let json = String(data: data, encoding: .utf8) {
            try keychain.setSecret(json, account: KeychainAccount.instagramAccessToken + ".meta")
        }
    }

    private static func randomURLSafe(_ byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
