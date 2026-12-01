import Foundation

public struct AppConfiguration: Sendable, Equatable {
    public var applicationSupportDirectory: URL
    public var databaseFileName: String
    public var mediaDirectoryName: String
    public var tempDirectoryName: String
    public var logRetentionDays: Int
    public var tempMediaRetentionHours: Int
    public var defaultRequestTimeout: TimeInterval
    public var claudeDefaultModel: String
    public var claudeMaxTokens: Int
    public var claudeAPIBaseURL: URL
    public var instagramGraphBaseURL: URL
    public var instagramOAuthBaseURL: URL
    /// Legacy field — prefer `InstagramPublicConfig.appID`. Kept for tests/fixtures.
    public var metaAppID: String?
    public var metaRedirectURI: String
    /// HTTPS endpoint that exchanges authorization codes using the server-held App Secret.
    public var instagramTokenExchangeURL: URL?
    public var keychainService: String

    public init(
        applicationSupportDirectory: URL? = nil,
        databaseFileName: String = "studio.sqlite",
        mediaDirectoryName: String = "Media",
        tempDirectoryName: String = "Temp",
        logRetentionDays: Int = 30,
        tempMediaRetentionHours: Int = 72,
        defaultRequestTimeout: TimeInterval = 60,
        /// Suggested default only — not guaranteed for every API key. Prefer Models API selection.
        claudeDefaultModel: String = "claude-sonnet-5-5",
        claudeMaxTokens: Int = 4096,
        claudeAPIBaseURL: URL = URL(string: "https://api.anthropic.com")!,
        instagramGraphBaseURL: URL = URL(string: "https://graph.instagram.com")!,
        instagramOAuthBaseURL: URL = InstagramPublicConfig.authorizeURL,
        metaAppID: String? = nil,
        metaRedirectURI: String = InstagramPublicConfig.redirectURI,
        instagramTokenExchangeURL: URL? = nil,
        keychainService: String = "com.instagramaistudio"
    ) {
        if let applicationSupportDirectory {
            self.applicationSupportDirectory = applicationSupportDirectory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.applicationSupportDirectory = base.appendingPathComponent("InstagramAIStudio", isDirectory: true)
        }
        self.databaseFileName = databaseFileName
        self.mediaDirectoryName = mediaDirectoryName
        self.tempDirectoryName = tempDirectoryName
        self.logRetentionDays = logRetentionDays
        self.tempMediaRetentionHours = tempMediaRetentionHours
        self.defaultRequestTimeout = defaultRequestTimeout
        self.claudeDefaultModel = claudeDefaultModel
        self.claudeMaxTokens = claudeMaxTokens
        self.claudeAPIBaseURL = claudeAPIBaseURL
        self.instagramGraphBaseURL = instagramGraphBaseURL
        self.instagramOAuthBaseURL = instagramOAuthBaseURL
        // Public App ID is always the shipped InstagramPublicConfig value for end users.
        // META_APP_ID env remains a test override only.
        self.metaAppID = metaAppID ?? ProcessInfo.processInfo.environment["META_APP_ID"] ?? InstagramPublicConfig.appID
        self.metaRedirectURI = metaRedirectURI
        if let instagramTokenExchangeURL {
            self.instagramTokenExchangeURL = instagramTokenExchangeURL
        } else if let env = ProcessInfo.processInfo.environment["INSTAGRAM_TOKEN_EXCHANGE_URL"],
                  let url = URL(string: env) {
            self.instagramTokenExchangeURL = url
        } else {
            self.instagramTokenExchangeURL = InstagramPublicConfig.bundledTokenExchangeURL
        }
        self.keychainService = keychainService
    }

    public var databaseURL: URL {
        applicationSupportDirectory.appendingPathComponent(databaseFileName)
    }

    public var mediaDirectoryURL: URL {
        applicationSupportDirectory.appendingPathComponent(mediaDirectoryName, isDirectory: true)
    }

    public var tempDirectoryURL: URL {
        applicationSupportDirectory.appendingPathComponent(tempDirectoryName, isDirectory: true)
    }

    public func validate() throws {
        guard !claudeDefaultModel.isEmpty else {
            throw AppError.configuration("claudeDefaultModel must not be empty")
        }
        guard claudeMaxTokens > 0 else {
            throw AppError.configuration("claudeMaxTokens must be positive")
        }
        guard defaultRequestTimeout > 0 else {
            throw AppError.configuration("defaultRequestTimeout must be positive")
        }
        guard logRetentionDays > 0 else {
            throw AppError.configuration("logRetentionDays must be positive")
        }
    }
}

public struct ModelCatalog: Sendable, Equatable {
    public var availableModels: [String]
    public var defaultModel: String

    public init(availableModels: [String], defaultModel: String) {
        self.availableModels = availableModels
        self.defaultModel = defaultModel
    }

    /// Local hints only — never treat these IDs as confirmed for the current API key.
    public static let `default` = ModelCatalog(
        availableModels: [
            "claude-sonnet-5-5",
            "claude-sonnet-5",
            "claude-sonnet-4-6",
            "claude-opus-5-5",
            "claude-haiku-5-5",
            "claude-haiku-4-5-20251001",
            "claude-sonnet-4-5-20250929",
            "claude-sonnet-4-5"
        ],
        defaultModel: "claude-sonnet-5-5"
    )

    /// Resolves the model ID to send. Never substitutes a different model when the preferred ID is unknown —
    /// unknown preferred IDs are returned as-is so the API can reject them explicitly.
    public func resolve(_ preferred: String?) throws -> String {
        let model = (preferred?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? defaultModel
        if preferred == nil, !availableModels.contains(model) {
            throw AppError.configuration(
                "Default Claude model '\(model)' is not in the local catalog \(availableModels). Update AppConfiguration / ModelCatalog."
            )
        }
        return model
    }

    public func contains(_ model: String) -> Bool {
        availableModels.contains(model)
    }

    /// Intersects a local hint list with Models API IDs. Empty remote list is not treated as confirmation.
    public func confirmed(fromRemote remote: [String]) -> [String] {
        let remoteSet = Set(remote)
        let confirmedHints = availableModels.filter { remoteSet.contains($0) }
        if !confirmedHints.isEmpty { return confirmedHints }
        return remote
    }
}
