import Foundation
import Core

/// Graph API client for Unified Login that proxies through the Worker.
/// SUAT never enters the macOS process.
public actor InstagramUnifiedAPIClient {
    public static let defaultMediaFields = InstagramUnifiedFields.mediaObject
    public static let defaultAccountFields = InstagramUnifiedFields.accountProfile

    private let configuration: AppConfiguration
    private let http: HTTPClient
    private let credentialProvider: @Sendable () async throws -> (id: String, secret: String)
    private let defaultAccountIDProvider: @Sendable () async throws -> String

    public init(
        configuration: AppConfiguration,
        http: HTTPClient = URLSessionHTTPClient(),
        credentialProvider: @escaping @Sendable () async throws -> (id: String, secret: String),
        defaultAccountIDProvider: @escaping @Sendable () async throws -> String
    ) {
        self.configuration = configuration
        self.http = http
        self.credentialProvider = credentialProvider
        self.defaultAccountIDProvider = defaultAccountIDProvider
    }

    /// Full profile for `get_instagram_account`. Never requests Unified-unsupported fields like `account_type`.
    public func fetchProfessionalAccount(accountID: String? = nil) async throws -> InstagramAccountDTO {
        let id = try await resolveAccountID(accountID)
        let data = try await proxy(path: id, query: ["fields": Self.defaultAccountFields])
        var account = try JSONDecoder().decode(InstagramAccountDTO.self, from: data)
        // Unified Login IG User has no account_type — do not invent BUSINESS.
        if account.accountType == nil || account.accountType?.isEmpty == true {
            account.accountType = InstagramUnifiedFields.unknownAccountType
        }
        return account
    }

    /// Lightweight identity for FK parent rows — does not pull optional metadata.
    public func fetchAccountIdentity(accountID: String? = nil) async throws -> InstagramAccountDTO {
        let id = try await resolveAccountID(accountID)
        let data = try await proxy(path: id, query: ["fields": InstagramUnifiedFields.accountIdentity])
        var account = try JSONDecoder().decode(InstagramAccountDTO.self, from: data)
        account.accountType = InstagramUnifiedFields.unknownAccountType
        return account
    }

    public func fetchMedia(accountID: String? = nil, limit: Int = 25) async throws -> [InstagramMediaDTO] {
        let page = try await fetchMediaPage(accountID: accountID, limit: limit, after: nil)
        return page.data
    }

    public func fetchMediaPage(
        accountID: String? = nil,
        limit: Int = 25,
        after: String? = nil
    ) async throws -> InstagramMediaPageDTO {
        let id = try await resolveAccountID(accountID)
        let clamped = min(max(limit, 1), 25)
        var query: [String: String] = [
            "fields": Self.defaultMediaFields,
            "limit": String(clamped)
        ]
        if let after, !after.isEmpty {
            query["after"] = after
        }
        let data = try await proxy(path: "\(id)/media", query: query)
        return try decodeMediaPage(data)
    }

    public func fetchMediaItem(mediaID: String) async throws -> InstagramMediaDTO {
        let trimmed = mediaID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AppError.validation("media_id is required")
        }
        let data = try await proxy(path: trimmed, query: ["fields": Self.defaultMediaFields])
        return try JSONDecoder().decode(InstagramMediaDTO.self, from: data)
    }

    public func fetchAccountInsights(
        accountID: String? = nil,
        metrics: [String],
        period: String = "day",
        since: Date? = nil,
        until: Date? = nil
    ) async throws -> [InsightMetricDTO] {
        let id = try await resolveAccountID(accountID)
        let plans = InstagramInsightsQueryBuilder.accountPlans(
            requestedMetrics: metrics,
            period: period,
            preferTimeSeriesForReach: false,
            since: since,
            until: until
        )
        var combined: [InsightMetricDTO] = []
        for plan in plans {
            let data = try await proxy(path: "\(id)/insights", query: plan.queryItems(), surface: .accountInsights)
            combined.append(contentsOf: try decodeInsights(data))
        }
        return combined
    }

    public func fetchMediaInsights(mediaID: String, metrics: [String]) async throws -> [InsightMetricDTO] {
        let plan = InstagramInsightsQueryBuilder.mediaPlan(metrics: metrics)
        return try await fetchMediaInsights(mediaID: mediaID, plan: plan)
    }

    /// Executes a typed Media Insights plan. Does not send Account Insights `metric_type`.
    /// Default plans omit `period` so Meta applies auto-lifetime.
    public func fetchMediaInsights(
        mediaID: String,
        plan: InstagramInsightsQueryPlan
    ) async throws -> [InsightMetricDTO] {
        guard plan.surface == .mediaInsights else {
            throw AppError.validation("media insights plan required")
        }
        let trimmed = mediaID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AppError.validation("media_id is required")
        }
        guard !plan.metrics.isEmpty else {
            throw AppError.validation("media insights metrics required")
        }
        let query = plan.queryItems()
        let data = try await proxy(
            path: "\(trimmed)/insights",
            query: query,
            surface: .mediaInsights,
            diagnosticsContext: ProxyDiagnosticsContext(
                mediaID: trimmed,
                requestedMetrics: plan.metrics,
                querySignature: plan.signature
            )
        )
        return try decodeInsights(data)
    }

    public func fetchAudienceInsights(accountID: String? = nil) async throws -> (metrics: [InsightMetricDTO], notes: [String]) {
        let id = try await resolveAccountID(accountID)
        var notes: [String] = []
        var collected: [InsightMetricDTO] = []
        let attempts: [(metric: String, breakdown: String)] = [
            ("follower_demographics", "country"),
            ("follower_demographics", "gender"),
            ("follower_demographics", "age")
        ]
        for attempt in attempts {
            do {
                let data = try await proxy(
                    path: "\(id)/insights",
                    query: [
                        "metric": attempt.metric,
                        "period": "lifetime",
                        "breakdown": attempt.breakdown
                    ],
                    surface: .accountInsights
                )
                let rows = try decodeInsights(data)
                if rows.isEmpty {
                    notes.append("\(attempt.metric)/\(attempt.breakdown): empty data set (Meta returns empty when unavailable — not zero)")
                } else {
                    collected.append(contentsOf: rows)
                }
            } catch {
                notes.append("\(attempt.metric)/\(attempt.breakdown): unavailable (\(error.localizedDescription))")
            }
        }
        return (collected, notes)
    }

    public func resolveBoundAccountID() async throws -> String {
        try await defaultAccountIDProvider()
    }

    private func resolveAccountID(_ explicit: String?) async throws -> String {
        if let explicit, !explicit.isEmpty {
            let bound = try await defaultAccountIDProvider()
            if explicit != bound {
                throw AppError.authorization(
                    "Account scope violation: requested \(explicit) is not the bound Instagram account \(bound)"
                )
            }
            return explicit
        }
        return try await defaultAccountIDProvider()
    }

    private struct ProxyDiagnosticsContext: Sendable {
        var mediaID: String?
        var mediaType: String?
        var mediaProductType: String?
        var requestedMetrics: [String]?
        var querySignature: String?
    }

    private func proxy(
        path: String,
        query: [String: String],
        surface: InstagramDataSurface? = nil,
        diagnosticsContext: ProxyDiagnosticsContext? = nil
    ) async throws -> Data {
        // Reject known-unsupported Unified fields before they hit Meta repeatedly.
        if let fields = query["fields"] {
            let requested = fields.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let bad = requested.first(where: { InstagramUnifiedFields.unsupportedAccountFields.contains($0) }) {
                throw AppError.validation(
                    "Instagram Unified Login API compatibility: field '\(bad)' is not available on IG User (graph.facebook.com). Use InstagramUnifiedFields.accountProfile instead."
                )
            }
        }

        let creds = try await credentialProvider()
        var request = URLRequest(url: InstagramUnifiedConfig.proxyURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(creds.id, forHTTPHeaderField: "X-Credential-Id")
        request.setValue(creds.secret, forHTTPHeaderField: "X-Credential-Secret")
        request.timeoutInterval = configuration.defaultRequestTimeout
        struct ProxyBody: Encodable {
            var method: String
            var path: String
            var query: [String: String]
        }
        request.httpBody = try JSONEncoder().encode(ProxyBody(method: "GET", path: path, query: query))

        let (data, response) = try await http.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppError.network("Invalid Unified proxy response")
        }
        if httpResponse.statusCode == 429 {
            throw AppError.rateLimited(retryAfter: nil)
        }
        let text = String(data: data, encoding: .utf8)
        if !(200..<300).contains(httpResponse.statusCode) {
            if httpResponse.statusCode == 403, (text ?? "").contains("account_scope_violation") {
                throw AppError.authorization("Media/account is outside the bound Instagram account scope (IDOR blocked)")
            }
            let diagnostics = InstagramGraphErrorClassifier.diagnose(
                status: httpResponse.statusCode,
                body: text,
                surface: surface,
                endpoint: "GET /\(path)",
                mediaID: diagnosticsContext?.mediaID,
                mediaType: diagnosticsContext?.mediaType,
                mediaProductType: diagnosticsContext?.mediaProductType,
                requestedMetrics: diagnosticsContext?.requestedMetrics ?? query["metric"]?.split(separator: ",").map(String.init),
                queryParameters: query,
                querySignature: diagnosticsContext?.querySignature
            )
            throw InstagramGraphErrorClassifier.appError(from: diagnostics)
        }
        return data
    }

    private func decodeInsights(_ data: Data) throws -> [InsightMetricDTO] {
        if data.isEmpty { return [] }
        struct Envelope: Decodable { let data: [InsightMetricDTO]? }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        return envelope.data ?? []
    }

    private func decodeMediaPage(_ data: Data) throws -> InstagramMediaPageDTO {
        struct PagingCursors: Decodable { let after: String? }
        struct Paging: Decodable {
            let cursors: PagingCursors?
            let next: String?
        }
        struct Envelope: Decodable {
            let data: [InstagramMediaDTO]
            let paging: Paging?
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        let cursor = envelope.paging?.cursors?.after
        let hasMore = cursor != nil && !(cursor?.isEmpty ?? true)
        return InstagramMediaPageDTO(data: envelope.data, nextCursor: cursor, hasMore: hasMore)
    }
}
