import Foundation
import Core
import Persistence
import AI
import MCP
import Instagram
import Video
import Dependencies
import Hermes
import Jobs

public final class AppRuntime: @unchecked Sendable {
    public let configuration: AppConfiguration
    public let container: ServiceContainer
    public let logger: Logger
    public let database: DatabaseManager
    public let keychain: KeychainStore
    public let approvalBroker: any ApprovalBroker
    public let jobCoordinator: JobCoordinator
    public let dependencyManager: DependencyManager
    public let hermesManager: HermesManager
    public let mcpRegistry: MCPRegistry
    public let permissionGate: ToolPermissionGate
    public let conversations: ConversationRepository
    public let audit: AuditLogRepository
    public let preferences: AppPreferencesRepository
    public let instagramRepository: InstagramRepository
    public let analyticsEngine: AnalyticsEngine
    /// Legacy Instagram Login OAuth (graph.instagram.com) — kept for migration compatibility.
    public let oauth: InstagramOAuthService
    /// Instagram API with Unified Login (graph.facebook.com via Worker; SUAT stays server-side).
    public let unifiedLogin: InstagramUnifiedLoginService
    public let ffmpegEngine: FFmpegEngine
    public private(set) var orchestrator: AIOrchestrator?
    public private(set) var features: FeatureAvailability
    public private(set) var initErrors: [String] = []
    /// Real Anthropic client used for Models API discovery (never logs the API key).
    private let claudeDiscoveryClient: ClaudeClient?

    private let eventContinuations = UnfairLockBox<[UUID: AsyncStream<BackendEvent>.Continuation]>([:])
    private let httpClient: HTTPClient

    public init(
        configuration: AppConfiguration = AppConfiguration(),
        keychain: KeychainStore? = nil,
        approvalBroker: (any ApprovalBroker)? = nil,
        logger: Logger = StructuredLogger(),
        http: HTTPClient = URLSessionHTTPClient(),
        claudeClient: (any ClaudeAPIClient)? = nil
    ) throws {
        try configuration.validate()
        try FileManager.default.createDirectory(at: configuration.applicationSupportDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: configuration.mediaDirectoryURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: configuration.tempDirectoryURL, withIntermediateDirectories: true)

        self.configuration = configuration
        self.logger = logger
        self.container = ServiceContainer()
        self.keychain = keychain ?? KeychainSecretsStore(service: configuration.keychainService)
        self.approvalBroker = approvalBroker ?? DenyByDefaultApprovalBroker()

        do {
            self.database = try DatabaseManager(databaseURL: configuration.databaseURL)
        } catch {
            throw AppError.persistence("Database init failed: \(error.localizedDescription)")
        }

        self.httpClient = http
        self.conversations = ConversationRepository(db: database)
        self.audit = AuditLogRepository(db: database)
        self.preferences = AppPreferencesRepository(db: database)
        self.instagramRepository = InstagramRepository(db: database)
        self.analyticsEngine = AnalyticsEngine(repository: instagramRepository)
        let jobRepo = JobRepository(db: database)
        self.jobCoordinator = JobCoordinator(repository: jobRepo, audit: audit, logger: logger)
        self.dependencyManager = DependencyManager(
            stateRepository: InstallationStateRepository(db: database),
            approvalBroker: self.approvalBroker
        )
        self.hermesManager = HermesManager(
            dependencyManager: dependencyManager,
            keychain: self.keychain,
            approvalBroker: self.approvalBroker
        )
        self.mcpRegistry = MCPRegistry(repository: MCPRegistryRepository(db: database))
        let roots = [configuration.mediaDirectoryURL, configuration.tempDirectoryURL, configuration.applicationSupportDirectory]
        self.permissionGate = ToolPermissionGate(
            policy: ToolPermissionPolicy(allowedRoots: roots),
            approvalBroker: self.approvalBroker
        )
        self.oauth = InstagramOAuthService(configuration: configuration, keychain: self.keychain, http: http)
        self.unifiedLogin = InstagramUnifiedLoginService(configuration: configuration, keychain: self.keychain, http: http)
        self.ffmpegEngine = FFmpegEngine()

        let profile = dependencyManager.detectSystem()
        var features = FeatureAvailability()
        features.nodeAvailable = profile.dependencies.first(where: { $0.id == "node" })?.available == true
        features.pythonAvailable = profile.dependencies.first(where: { $0.id == "python" })?.available == true
        features.ffmpegAvailable = profile.dependencies.first(where: { $0.id == "ffmpeg" })?.available == true
        features.hermesAvailable = profile.dependencies.first(where: { $0.id == "hermes" })?.available == true
        features.claudeCredentialState = .loading
        features.instagramCredentialState = .loading
        do {
            features.claudeConfigured = try self.keychain.hasSecret(account: KeychainAccount.anthropicAPIKey)
            features.claudeCredentialState = features.claudeConfigured ? .configured : .notConfigured
        } catch {
            features.claudeConfigured = false
            features.claudeCredentialState = Self.credentialState(for: error)
            logger.error("Credential availability check failed", metadata: ["credential": "claude_api_key", "status": Self.safeKeychainStatus(error)])
        }
        features.metaAppConfigured = configuration.instagramTokenExchangeURL != nil
            || InstagramPublicConfig.bundledTokenExchangeURL != nil
        do {
            let legacyAuth = try self.keychain.hasSecret(account: KeychainAccount.instagramAccessToken)
            let unifiedID = try self.keychain.hasSecret(account: KeychainAccount.unifiedCredentialID)
            let unifiedSecret = try self.keychain.hasSecret(account: KeychainAccount.unifiedCredentialSecret)
            features.instagramAuthenticated = legacyAuth || (unifiedID && unifiedSecret)
            features.instagramCredentialState = features.instagramAuthenticated ? .configured : .notConfigured
        } catch {
            features.instagramAuthenticated = false
            features.instagramCredentialState = Self.credentialState(for: error)
            logger.error("Credential availability check failed", metadata: ["credential": "instagram", "status": Self.safeKeychainStatus(error)])
        }
        self.features = features

        let discoveryClient = ClaudeClient(configuration: configuration, keychain: self.keychain, http: http)
        self.claudeDiscoveryClient = discoveryClient
        let client: any ClaudeAPIClient = claudeClient ?? discoveryClient

        let videoHandler = VideoJobHandler(
            engine: ffmpegEngine,
            allowedRoot: configuration.applicationSupportDirectory,
            approvalBroker: self.approvalBroker
        )
        Task {
            await jobCoordinator.register(videoHandler)
            try? await jobCoordinator.recoverIncomplete()
        }

        let analyticsProvider: @Sendable (Int) async throws -> GroundedAnalyticsPayload = { [analyticsEngine, oauth, unifiedLogin] days in
            let unifiedProfile = try? await unifiedLogin.storedProfile()
            let legacyToken = try? await oauth.storedToken()
            let accountId = unifiedProfile?.instagramAccountID
                ?? legacyToken?.userID
                ?? "unknown"
            let authenticated = (try? await unifiedLogin.isAuthenticated()) == true
                || (legacyToken != nil && !(legacyToken?.isExpired ?? true))
            guard authenticated else {
                return GroundedAnalyticsPayload(
                    report: nil,
                    source: "keychain",
                    note: "NOT LIVE VERIFIED — credentials unavailable or expired"
                )
            }
            if let legacyToken, unifiedProfile == nil,
               !legacyToken.permissions.isEmpty,
               !legacyToken.permissions.contains(InstagramPublicConfig.insightsScope) {
                return GroundedAnalyticsPayload(
                    report: nil,
                    source: "keychain",
                    note: "NOT LIVE VERIFIED — missing \(InstagramPublicConfig.insightsScope); metrics are not fabricated"
                )
            }
            let end = Date()
            let start = Calendar.current.date(byAdding: .day, value: -days, to: end) ?? end
            let report = try? analyticsEngine.buildReport(
                accountId: accountId,
                periodStart: start,
                periodEnd: end,
                expectedMetrics: ["reach", "views", "likes", "comments", "saves", "shares"]
            )
            return GroundedAnalyticsPayload(
                report: report,
                source: "sqlite+keychain",
                note: report == nil || (report?.observedMetrics.isEmpty ?? true)
                    ? "NOT LIVE VERIFIED — no persisted metrics for \(accountId); live Graph sync required"
                    : "Observed metrics from local store for \(accountId)"
            )
        }

        let remoteModels: (@Sendable () async throws -> [String])? = {
            // Only enforce live catalog when chatting through the real Anthropic client.
            // Injected fixture clients skip remote validation.
            if claudeClient != nil { return nil }
            return { [discoveryClient] in
                try await discoveryClient.listModelIDs()
            }
        }()

        let unified = self.unifiedLogin
        let intelligenceClient = InstagramUnifiedAPIClient(
            configuration: configuration,
            http: http,
            credentialProvider: { try await unified.credentialHeaders() },
            defaultAccountIDProvider: {
                guard let id = try await unified.storedProfile()?.instagramAccountID else {
                    throw AppError.authentication("Instagram account ID missing — reconnect Unified Login")
                }
                return id
            }
        )
        let intelligence = InstagramIntelligenceService(
            client: intelligenceClient,
            repository: instagramRepository,
            analytics: analyticsEngine
        )

        self.orchestrator = AIOrchestrator(
            client: client,
            conversations: conversations,
            audit: audit,
            permissionGate: permissionGate,
            configuration: configuration,
            analyticsProvider: analyticsProvider,
            videoPlanner: { request in
                // Typed plan stub: LLM cannot pass raw ffmpeg args. Unchanged by Instagram intelligence work.
                _ = request
                return VideoEditPlan(operations: [], requiresApproval: true)
            },
            instagramIntelligence: intelligence,
            remoteModelIDsProvider: remoteModels
        )

        container.registerSingleton(AppConfiguration.self, instance: configuration)
        container.registerSingleton(KeychainStore.self, instance: self.keychain)
        logger.info("AppRuntime initialized", metadata: [
            "ffmpeg": String(features.ffmpegAvailable),
            "claude": String(features.claudeConfigured)
        ])
    }

    public func events() -> AsyncStream<BackendEvent> {
        AsyncStream { continuation in
            let id = UUID()
            self.eventContinuations.withLock { $0[id] = continuation }
            continuation.onTermination = { [eventContinuations] _ in
                eventContinuations.withLock { $0[id] = nil }
            }
        }
    }

    public func publish(_ event: BackendEvent) {
        let conts = eventContinuations.withLock { Array($0.values) }
        for c in conts { c.yield(event) }
    }

    public func onboardingStatus() -> OnboardingStatusDTO {
        var incomplete: [String] = []
        if !features.claudeConfigured { incomplete.append("configure_claude_api_key") }
        if !features.instagramAuthenticated { incomplete.append("instagram_oauth") }
        if !features.ffmpegAvailable { incomplete.append("install_ffmpeg") }
        let completed = (try? preferences.getBool(AppPreferenceKey.onboardingCompleted)) ?? false
        return OnboardingStatusDTO(
            claudeConfigured: features.claudeConfigured,
            instagramAuthenticated: features.instagramAuthenticated,
            dependenciesReady: features.ffmpegAvailable,
            hermesOptionalReady: features.hermesAvailable,
            onboardingCompleted: completed,
            incompleteSteps: incomplete
        )
    }

    public func diagnostics() -> DiagnosticsDTO {
        DiagnosticsDTO(
            features: features,
            system: dependencyManager.detectSystem(),
            hermes: hermesManager.status(),
            databasePath: configuration.databaseURL.path
        )
    }

    public func setClaudeAPIKey(_ key: String) throws {
        try keychain.setSecret(key, account: KeychainAccount.anthropicAPIKey)
        features.claudeConfigured = true
        publish(.featureAvailability(features))
    }

    public func clearClaudeAPIKey() throws {
        try keychain.deleteSecret(account: KeychainAccount.anthropicAPIKey)
        features.claudeConfigured = false
        publish(.featureAvailability(features))
    }

    public func clearInstagramCredentials() async throws {
        try await unifiedLogin.clearCredentials()
        try await oauth.clearTokens()
        features.instagramAuthenticated = false
        publish(.featureAvailability(features))
    }

    /// Connect via Instagram Unified Login (default). SUAT never enters the client.
    @discardableResult
    public func connectInstagram(openURL: @escaping @Sendable (URL) -> Void) async throws -> InstagramUnifiedLoginService.LinkedProfile {
        let profile = try await unifiedLogin.authorizeInteractively(openURL: openURL)
        features.instagramAuthenticated = true
        publish(.featureAvailability(features))
        return profile
    }

    /// Legacy Instagram Login flow (loopback + client-held user token). Isolated for migration rollback tests.
    @discardableResult
    public func connectInstagramLegacy(openURL: @escaping @Sendable (URL) -> Void) async throws -> InstagramTokenSet {
        let token = try await oauth.authorizeInteractively(openURL: openURL)
        features.instagramAuthenticated = true
        publish(.featureAvailability(features))
        return token
    }

    public func setOnboardingCompleted(_ value: Bool) throws {
        try preferences.setBool(AppPreferenceKey.onboardingCompleted, value)
    }

    public func markInstagramAuthenticated(_ value: Bool = true) {
        features.instagramAuthenticated = value
        publish(.featureAvailability(features))
    }

    public func linkedInstagramAccount() async -> LinkedInstagramAccountDTO {
        do {
            if try await unifiedLogin.isAuthenticated(),
               let profile = try await unifiedLogin.storedProfile() {
                return LinkedInstagramAccountDTO(
                    userID: profile.instagramAccountID,
                    username: profile.username,
                    authenticated: true,
                    tokenExpired: false,
                    permissions: InstagramUnifiedConfig.expectedPermissions,
                    note: profile.username.map { "@\($0) · Unified Login" } ?? "Connected · Unified Login"
                )
            }

            guard let token = try await oauth.storedToken() else {
                return LinkedInstagramAccountDTO(
                    userID: nil,
                    username: nil,
                    authenticated: false,
                    tokenExpired: false,
                    permissions: [],
                    note: "Instagram not connected"
                )
            }
            var username = token.username
            var userID = token.userID
            if (username == nil || userID == nil), !token.isExpired {
                let oauth = self.oauth
                let client = InstagramGraphClient(
                    configuration: configuration,
                    http: httpClient,
                    tokenProvider: {
                        guard let t = try await oauth.storedToken()?.accessToken else {
                            throw AppError.authentication("Instagram token missing")
                        }
                        return t
                    }
                )
                if let me = try? await client.fetchMe() {
                    username = me.username
                    userID = me.id
                    try? await oauth.updateStoredProfile(
                        userID: me.id,
                        username: me.username,
                        permissions: token.permissions
                    )
                }
            }
            return LinkedInstagramAccountDTO(
                userID: userID,
                username: username,
                authenticated: true,
                tokenExpired: token.isExpired,
                permissions: token.permissions,
                note: token.isExpired
                    ? "Token expired — reconnect Instagram"
                    : (username.map { "@\($0) · Legacy Login" } ?? "Connected · Legacy Login")
            )
        } catch {
            return LinkedInstagramAccountDTO(
                userID: nil,
                username: nil,
                authenticated: false,
                tokenExpired: false,
                permissions: [],
                note: "Keychain read failed: \(error.localizedDescription)"
            )
        }
    }

    public func syncInstagramAnalytics(days: Int = 7) async -> AnalyticsSyncResultDTO {
        do {
            if try await unifiedLogin.isAuthenticated() {
                return try await syncUnifiedAnalytics()
            }
            return try await syncLegacyAnalytics()
        } catch {
            let message = error.localizedDescription
            let note: String
            if message.localizedCaseInsensitiveContains("permission")
                || message.localizedCaseInsensitiveContains("(#10)")
                || message.localizedCaseInsensitiveContains("oauth")
                || message.localizedCaseInsensitiveContains("revoked") {
                note = "Instagram API denied insights access. Check permissions — metrics are not fabricated. (\(message))"
            } else {
                note = "Graph sync failed: \(message)"
            }
            return AnalyticsSyncResultDTO(
                success: false,
                accountId: nil,
                persistedCount: 0,
                note: note
            )
        }
    }

    private func syncUnifiedAnalytics() async throws -> AnalyticsSyncResultDTO {
        let unified = self.unifiedLogin
        guard let profile = try await unified.storedProfile(),
              let accountId = profile.instagramAccountID else {
            return AnalyticsSyncResultDTO(
                success: false,
                accountId: nil,
                persistedCount: 0,
                note: "NOT LIVE VERIFIED — Unified Login profile incomplete; reconnect Instagram"
            )
        }
        let client = InstagramUnifiedAPIClient(
            configuration: configuration,
            http: httpClient,
            credentialProvider: { try await unified.credentialHeaders() },
            defaultAccountIDProvider: {
                guard let id = try await unified.storedProfile()?.instagramAccountID else {
                    throw AppError.authentication("Instagram account ID missing")
                }
                return id
            }
        )
        let me = try await client.fetchProfessionalAccount(accountID: accountId)
        let account = InstagramAccountRecord(
            id: me.id,
            username: me.username,
            accountType: me.accountType ?? InstagramUnifiedFields.unknownAccountType
        )
        let insights = try await client.fetchAccountInsights(
            accountID: me.id,
            metrics: ["reach", "views", "likes", "comments", "saves", "shares"],
            period: "day"
        )
        // Parent account must exist before instagram_metrics.account_id FK insert.
        let observed = try analyticsEngine.persistInsights(
            account: account,
            media: nil,
            insights: insights,
            provenance: "instagram.unified.graph.facebook"
        )
        publish(.diagnostic("Unified analytics sync persisted \(observed.count) metrics for \(me.id)"))
        return AnalyticsSyncResultDTO(
            success: true,
            accountId: me.id,
            persistedCount: observed.count,
            note: "Live Unified Graph sync completed — verify metrics completeness in Analytics"
        )
    }

    private func syncLegacyAnalytics() async throws -> AnalyticsSyncResultDTO {
        guard let token = try await oauth.storedToken(), !token.isExpired else {
            return AnalyticsSyncResultDTO(
                success: false,
                accountId: nil,
                persistedCount: 0,
                note: "NOT LIVE VERIFIED — credentials unavailable or expired; Graph sync skipped"
            )
        }
        let accountId = token.userID ?? "me"
        let oauth = self.oauth
        let client = InstagramGraphClient(
            configuration: configuration,
            http: httpClient,
            tokenProvider: {
                guard let t = try await oauth.storedToken()?.accessToken else {
                    throw AppError.authentication("Instagram token missing")
                }
                return t
            }
        )
        let me: InstagramAccountDTO
        if token.userID == nil {
            me = try await client.fetchMe()
        } else {
            me = InstagramAccountDTO(id: accountId, username: accountId)
        }
        let hasInsightsPermission = token.permissions.isEmpty
            || token.permissions.contains(InstagramPublicConfig.insightsScope)
        guard hasInsightsPermission else {
            return AnalyticsSyncResultDTO(
                success: false,
                accountId: me.id,
                persistedCount: 0,
                note: "Missing permission \(InstagramPublicConfig.insightsScope). Reconnect Instagram after Meta grants Insights access — metrics are not fabricated."
            )
        }
        let insights = try await client.fetchAccountInsights(
            userID: me.id,
            metrics: ["reach", "views", "likes", "comments", "saves", "shares"],
            period: "day"
        )
        let account = InstagramAccountRecord(
            id: me.id,
            username: me.username,
            accountType: me.accountType
        )
        // Parent account must exist before instagram_metrics.account_id FK insert.
        let observed = try analyticsEngine.persistInsights(
            account: account,
            media: nil,
            insights: insights,
            provenance: "instagram.graph.live"
        )
        publish(.diagnostic("Analytics sync persisted \(observed.count) metrics for \(me.id)"))
        return AnalyticsSyncResultDTO(
            success: true,
            accountId: me.id,
            persistedCount: observed.count,
            note: "Live Graph sync completed — verify metrics completeness in Analytics"
        )
    }

    public func chatMessages(conversationId: String) throws -> [ChatMessageDTO] {
        try conversations.messages(conversationId: conversationId).map { message in
            Self.mapChatMessage(message)
        }
    }

    static func mapChatMessage(_ message: MessageRecord) -> ChatMessageDTO {
        let blocks: [ClaudeContentBlock]
        if let data = message.contentJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([ClaudeContentBlock].self, from: data) {
            blocks = decoded
        } else {
            blocks = []
        }

        let textParts = blocks.compactMap { block -> String? in
            if case .text(let t) = block { return t }
            return nil
        }
        let text = textParts.joined()

        let toolNames = blocks.compactMap { block -> String? in
            if case .toolUse(_, let name, _) = block { return name }
            return nil
        }
        let toolResults = blocks.compactMap { block -> String? in
            if case .toolResult(_, let content, let isError) = block {
                let prefix = isError ? "Tool error" : "Tool result"
                let clipped = content.count > 280 ? String(content.prefix(280)) + "…" : content
                return "\(prefix): \(clipped)"
            }
            return nil
        }

        let summary: String?
        if message.role == "assistant", text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !toolNames.isEmpty {
            summary = "Used tool: \(toolNames.joined(separator: ", "))"
        } else if message.role == "tool", !toolResults.isEmpty {
            summary = toolResults.joined(separator: "\n")
        } else if !toolNames.isEmpty {
            summary = "Used tool: \(toolNames.joined(separator: ", "))"
        } else {
            summary = nil
        }

        let displayText: String
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            displayText = text
        } else if message.role == "tool" {
            displayText = summary ?? ""
        } else {
            displayText = text
        }

        return ChatMessageDTO(
            id: message.id,
            conversationId: message.conversationId,
            role: message.role,
            text: displayText,
            createdAt: message.createdAt,
            toolSummary: summary
        )
    }

    public func recentJobs(limit: Int = 12) async throws -> [RecentJobDTO] {
        let jobs = try await jobCoordinator.recent(limit: limit)
        return jobs.map {
            RecentJobDTO(
                id: $0.id,
                kind: $0.kind,
                state: $0.state.rawValue,
                progress: $0.progress,
                errorMessage: $0.errorMessage,
                updatedAt: $0.updatedAt
            )
        }
    }

    public func inspectMedia(path: String) async throws -> MediaInspection {
        try await ffmpegEngine.inspect(path: path)
    }

    private static func safeKeychainStatus(_ error: Error) -> String {
        let description = error.localizedDescription
        return description.range(of: #"-?\d+"#, options: .regularExpression) != nil ? description : "unknown"
    }

    private static func credentialState(for error: Error) -> CredentialAvailability {
        let text = error.localizedDescription.lowercased()
        return text.contains("-25308") || text.contains("-25293") ? .accessDenied : .error
    }

    public func refreshFeatureFlags() {
        let profile = dependencyManager.detectSystem()
        features.nodeAvailable = profile.dependencies.first(where: { $0.id == "node" })?.available == true
        features.pythonAvailable = profile.dependencies.first(where: { $0.id == "python" })?.available == true
        features.ffmpegAvailable = profile.dependencies.first(where: { $0.id == "ffmpeg" })?.available == true
        features.hermesAvailable = profile.dependencies.first(where: { $0.id == "hermes" })?.available == true
        do {
            features.claudeConfigured = try keychain.hasSecret(account: KeychainAccount.anthropicAPIKey)
            features.claudeCredentialState = features.claudeConfigured ? .configured : .notConfigured
        } catch {
            features.claudeConfigured = false
            features.claudeCredentialState = Self.credentialState(for: error)
            logger.error("Credential availability check failed", metadata: ["credential": "claude_api_key", "status": Self.safeKeychainStatus(error)])
        }
        features.metaAppConfigured = configuration.instagramTokenExchangeURL != nil
            || InstagramPublicConfig.bundledTokenExchangeURL != nil
        do {
            let legacyAuth = try keychain.hasSecret(account: KeychainAccount.instagramAccessToken)
            let unifiedID = try keychain.hasSecret(account: KeychainAccount.unifiedCredentialID)
            let unifiedSecret = try keychain.hasSecret(account: KeychainAccount.unifiedCredentialSecret)
            features.instagramAuthenticated = legacyAuth || (unifiedID && unifiedSecret)
            features.instagramCredentialState = features.instagramAuthenticated ? .configured : .notConfigured
        } catch {
            features.instagramAuthenticated = false
            features.instagramCredentialState = Self.credentialState(for: error)
            logger.error("Credential availability check failed", metadata: ["credential": "instagram", "status": Self.safeKeychainStatus(error)])
        }
        publish(.featureAvailability(features))
    }

    public func chat(conversationId: String?, text: String, model: String? = nil) async throws -> OrchestratorResult {
        guard let orchestrator else {
            throw AppError.configuration("Orchestrator unavailable")
        }
        let preferred = try? preferences.getString(AppPreferenceKey.claudePreferredModel)
        // Preferred default applies only to new conversations unless caller overrides.
        let effectiveModel: String?
        if model != nil {
            effectiveModel = model
        } else if conversationId == nil {
            effectiveModel = preferred
        } else {
            effectiveModel = nil
        }
        let result = try await orchestrator.handleUserMessage(
            conversationId: conversationId,
            text: text,
            model: effectiveModel
        )
        publish(.chatDelta(conversationId: result.conversationId, text: result.assistantText))
        return result
    }

    /// Lists model IDs from Anthropic Models API for the current Keychain key. Does not call Messages.
    public func listClaudeModelIDs() async throws -> [String] {
        guard let claudeDiscoveryClient else {
            throw AppError.configuration("Claude discovery client unavailable")
        }
        guard features.claudeConfigured || ((try? keychain.hasSecret(account: KeychainAccount.anthropicAPIKey)) ?? false) else {
            throw AppError.authentication("Anthropic API key not found in Keychain")
        }
        return try await claudeDiscoveryClient.listModelIDs()
    }

    public func preferredClaudeModel() -> String {
        if let stored = try? preferences.getString(AppPreferenceKey.claudePreferredModel),
           !stored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return stored
        }
        return configuration.claudeDefaultModel
    }

    public func setPreferredClaudeModel(_ model: String) throws {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AppError.validation("Claude model ID must not be empty")
        }
        try preferences.setString(AppPreferenceKey.claudePreferredModel, trimmed)
    }

    /// Changes the conversation model while keeping message history.
    public func updateConversationModel(conversationId: String, model: String) throws {
        try conversations.updateModel(conversationId: conversationId, model: model)
    }

    public func shutdown() async {
        logger.info("AppRuntime shutting down")
        let conts = eventContinuations.withLock { state -> [AsyncStream<BackendEvent>.Continuation] in
            let values = Array(state.values)
            state.removeAll()
            return values
        }
        for c in conts { c.finish() }
    }
}
