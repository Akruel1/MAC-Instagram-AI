import Foundation
import Core

/// Instagram API with Unified Login provider.
/// SUAT never leaves the Cloudflare Worker; the macOS app holds only opaque API credentials.
public actor InstagramUnifiedLoginService {
    public struct LinkedProfile: Sendable, Equatable, Codable {
        public var clientBusinessID: String?
        public var instagramAccountID: String?
        public var username: String?
        public var configID: String
        public var credentialID: String
        public var accounts: [InstagramAccountDTO]

        public init(
            clientBusinessID: String?,
            instagramAccountID: String?,
            username: String?,
            configID: String,
            credentialID: String,
            accounts: [InstagramAccountDTO] = []
        ) {
            self.clientBusinessID = clientBusinessID
            self.instagramAccountID = instagramAccountID
            self.username = username
            self.configID = configID
            self.credentialID = credentialID
            self.accounts = accounts
        }
    }

    private let configuration: AppConfiguration
    private let keychain: KeychainStore
    private let http: HTTPClient
    private let pollIntervalNanoseconds: UInt64
    private let pollTimeoutNanoseconds: UInt64

    public init(
        configuration: AppConfiguration,
        keychain: KeychainStore,
        http: HTTPClient = URLSessionHTTPClient(),
        pollIntervalNanoseconds: UInt64 = 1_500_000_000,
        pollTimeoutNanoseconds: UInt64 = 180_000_000_000
    ) {
        self.configuration = configuration
        self.keychain = keychain
        self.http = http
        self.pollIntervalNanoseconds = pollIntervalNanoseconds
        self.pollTimeoutNanoseconds = pollTimeoutNanoseconds
    }

    public func isAuthenticated() throws -> Bool {
        try keychain.hasSecret(account: KeychainAccount.unifiedCredentialID)
            && keychain.hasSecret(account: KeychainAccount.unifiedCredentialSecret)
    }

    public func storedProfile() throws -> LinkedProfile? {
        guard let meta = try keychain.getSecret(account: KeychainAccount.unifiedAccountMeta),
              let data = meta.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(LinkedProfile.self, from: data)
    }

    public func credentialHeaders() throws -> (id: String, secret: String) {
        guard let id = try keychain.getSecret(account: KeychainAccount.unifiedCredentialID),
              let secret = try keychain.getSecret(account: KeychainAccount.unifiedCredentialSecret),
              !id.isEmpty, !secret.isEmpty else {
            throw AppError.authentication("Unified Login credential missing — reconnect Instagram")
        }
        return (id, secret)
    }

    /// Full interactive Unified Login: create session → browser → poll → complete → Keychain (no SUAT).
    public func authorizeInteractively(openURL: @escaping @Sendable (URL) -> Void) async throws -> LinkedProfile {
        let created = try await createSession()
        guard let loginURL = URL(string: created.loginURL) else {
            throw AppError.configuration("Invalid Unified Login URL from exchange service")
        }
        openURL(loginURL)

        let authorized = try await pollUntilAuthorized(
            sessionID: created.sessionID,
            clientProof: created.clientProof
        )

        let selectedID: String?
        if authorized.instagramAccounts.count == 1 {
            selectedID = authorized.instagramAccounts.first?.id
        } else if authorized.instagramAccounts.count > 1 {
            // Prefer previously selected if Worker already chose; otherwise first account for admin test.
            selectedID = authorized.selectedInstagramAccountID ?? authorized.instagramAccounts.first?.id
        } else {
            throw AppError.authentication("No Instagram professional account was shared")
        }

        let completed = try await completeSession(
            sessionID: created.sessionID,
            clientProof: created.clientProof,
            selectedInstagramAccountID: selectedID
        )

        guard let credentialID = completed.credentialID,
              let credentialSecret = completed.credentialSecret else {
            throw AppError.authentication("Exchange service did not issue an API credential")
        }

        let account = completed.instagramAccounts.first(where: { $0.id == (completed.selectedInstagramAccountID ?? selectedID) })
            ?? completed.instagramAccounts.first
        let profile = LinkedProfile(
            clientBusinessID: completed.clientBusinessID,
            instagramAccountID: account?.id ?? selectedID,
            username: account?.username,
            configID: completed.configID ?? InstagramUnifiedConfig.configurationID,
            credentialID: credentialID,
            accounts: completed.instagramAccounts
        )
        try persist(profile: profile, credentialSecret: credentialSecret)
        return profile
    }

    public func clearCredentials() async throws {
        if let id = try keychain.getSecret(account: KeychainAccount.unifiedCredentialID),
           let secret = try keychain.getSecret(account: KeychainAccount.unifiedCredentialSecret) {
            _ = try? await disconnectRemote(credentialID: id, credentialSecret: secret)
        }
        try keychain.deleteSecret(account: KeychainAccount.unifiedCredentialID)
        try keychain.deleteSecret(account: KeychainAccount.unifiedCredentialSecret)
        try keychain.deleteSecret(account: KeychainAccount.unifiedAccountMeta)
    }

    // MARK: - Worker API

    private struct CreatedSession: Decodable {
        let sessionID: String
        let state: String
        let clientProof: String
        let loginURL: String
        let configID: String?
        let expiresAt: TimeInterval?

        enum CodingKeys: String, CodingKey {
            case sessionID = "session_id"
            case state
            case clientProof = "client_proof"
            case loginURL = "login_url"
            case configID = "config_id"
            case expiresAt = "expires_at"
        }
    }

    private struct SessionStatus: Decodable {
        let sessionID: String?
        let status: String
        let error: String?
        let clientBusinessID: String?
        let configID: String?
        let selectedInstagramAccountID: String?
        let instagramAccounts: [InstagramAccountDTO]
        let credentialID: String?
        let credentialSecret: String?

        enum CodingKeys: String, CodingKey {
            case sessionID = "session_id"
            case status, error
            case clientBusinessID = "client_business_id"
            case configID = "config_id"
            case selectedInstagramAccountID = "selected_instagram_account_id"
            case instagramAccounts = "instagram_accounts"
            case credentialID = "credential_id"
            case credentialSecret = "credential_secret"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sessionID = try c.decodeIfPresent(String.self, forKey: .sessionID)
            status = try c.decode(String.self, forKey: .status)
            error = try c.decodeIfPresent(String.self, forKey: .error)
            clientBusinessID = try c.decodeIfPresent(String.self, forKey: .clientBusinessID)
            configID = try c.decodeIfPresent(String.self, forKey: .configID)
            selectedInstagramAccountID = try c.decodeIfPresent(String.self, forKey: .selectedInstagramAccountID)
            instagramAccounts = try c.decodeIfPresent([InstagramAccountDTO].self, forKey: .instagramAccounts) ?? []
            credentialID = try c.decodeIfPresent(String.self, forKey: .credentialID)
            credentialSecret = try c.decodeIfPresent(String.self, forKey: .credentialSecret)
        }
    }

    private func createSession() async throws -> CreatedSession {
        var request = URLRequest(url: InstagramUnifiedConfig.createSessionURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        request.timeoutInterval = configuration.defaultRequestTimeout
        let (data, response) = try await http.data(for: request)
        try throwIfNeeded(response, data: data)
        return try JSONDecoder().decode(CreatedSession.self, from: data)
    }

    private func pollUntilAuthorized(sessionID: String, clientProof: String) async throws -> SessionStatus {
        let deadline = DispatchTime.now().uptimeNanoseconds + pollTimeoutNanoseconds
        while DispatchTime.now().uptimeNanoseconds < deadline {
            let status = try await getSession(sessionID: sessionID, clientProof: clientProof)
            switch status.status {
            case "authorized", "credential_issued":
                return status
            case "denied":
                throw AppError.authentication(status.error ?? "Instagram authorization was denied")
            case "failed":
                throw AppError.authentication(status.error ?? "Instagram authorization failed")
            case "expired":
                throw AppError.authentication("OAuth session expired")
            default:
                try await Task.sleep(nanoseconds: pollIntervalNanoseconds)
            }
        }
        throw AppError.timeout("Timed out waiting for Instagram Unified Login")
    }

    private func getSession(sessionID: String, clientProof: String) async throws -> SessionStatus {
        var request = URLRequest(url: InstagramUnifiedConfig.sessionURL(sessionID))
        request.httpMethod = "GET"
        request.setValue(clientProof, forHTTPHeaderField: "X-Client-Proof")
        request.timeoutInterval = configuration.defaultRequestTimeout
        let (data, response) = try await http.data(for: request)
        try throwIfNeeded(response, data: data)
        return try JSONDecoder().decode(SessionStatus.self, from: data)
    }

    private func completeSession(
        sessionID: String,
        clientProof: String,
        selectedInstagramAccountID: String?
    ) async throws -> SessionStatus {
        var request = URLRequest(url: InstagramUnifiedConfig.completeSessionURL(sessionID))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(clientProof, forHTTPHeaderField: "X-Client-Proof")
        var body: [String: String] = ["client_proof": clientProof]
        if let selectedInstagramAccountID {
            body["selected_instagram_account_id"] = selectedInstagramAccountID
        }
        request.httpBody = try JSONEncoder().encode(body)
        request.timeoutInterval = configuration.defaultRequestTimeout
        let (data, response) = try await http.data(for: request)
        try throwIfNeeded(response, data: data)
        return try JSONDecoder().decode(SessionStatus.self, from: data)
    }

    private func disconnectRemote(credentialID: String, credentialSecret: String) async throws {
        var request = URLRequest(url: InstagramUnifiedConfig.disconnectURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(credentialID, forHTTPHeaderField: "X-Credential-Id")
        request.setValue(credentialSecret, forHTTPHeaderField: "X-Credential-Secret")
        request.httpBody = try JSONEncoder().encode([
            "credential_id": credentialID,
            "credential_secret": credentialSecret
        ])
        _ = try await http.data(for: request)
    }

    private func persist(profile: LinkedProfile, credentialSecret: String) throws {
        try keychain.setSecret(profile.credentialID, account: KeychainAccount.unifiedCredentialID)
        try keychain.setSecret(credentialSecret, account: KeychainAccount.unifiedCredentialSecret)
        let data = try JSONEncoder().encode(profile)
        if let json = String(data: data, encoding: .utf8) {
            try keychain.setSecret(json, account: KeychainAccount.unifiedAccountMeta)
        }
    }

    private func throwIfNeeded(_ response: URLResponse, data: Data) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppError.network("Invalid Unified Login response")
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let text = String(data: data, encoding: .utf8)
            throw ErrorClassifier.classifyHTTP(status: httpResponse.statusCode, body: Self.redact(text))
        }
    }

    private static func redact(_ text: String?) -> String? {
        guard var text else { return nil }
        // Never surface tokens if a misconfigured server echoes them.
        text = text.replacingOccurrences(
            of: #"("access_token"|"client_proof"|"credential_secret")\s*:\s*"[^"]+""#,
            with: "$1\":\"[REDACTED]\"",
            options: .regularExpression
        )
        return text
    }
}
