import Foundation
import Core

public struct InstagramAccountDTO: Sendable, Equatable, Codable {
    public var id: String
    public var username: String
    public var accountType: String?
    public var name: String?
    public var biography: String?
    public var website: String?
    public var followersCount: Int?
    public var followsCount: Int?
    public var mediaCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, username, name, biography, website
        case accountType = "account_type"
        case followersCount = "followers_count"
        case followsCount = "follows_count"
        case mediaCount = "media_count"
    }

    public init(
        id: String,
        username: String,
        accountType: String? = nil,
        name: String? = nil,
        biography: String? = nil,
        website: String? = nil,
        followersCount: Int? = nil,
        followsCount: Int? = nil,
        mediaCount: Int? = nil
    ) {
        self.id = id
        self.username = username
        self.accountType = accountType
        self.name = name
        self.biography = biography
        self.website = website
        self.followersCount = followersCount
        self.followsCount = followsCount
        self.mediaCount = mediaCount
    }
}

public struct InstagramMediaDTO: Sendable, Equatable, Codable {
    public var id: String
    public var mediaType: String
    public var mediaProductType: String?
    public var caption: String?
    public var permalink: String?
    public var timestamp: String?
    public var thumbnailURL: String?
    public var childrenCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, caption, permalink, timestamp
        case mediaType = "media_type"
        case mediaProductType = "media_product_type"
        case thumbnailURL = "thumbnail_url"
        case children
    }

    private struct ChildrenEnvelope: Decodable {
        struct Node: Decodable { let id: String? }
        let data: [Node]?
    }

    public init(
        id: String,
        mediaType: String,
        mediaProductType: String? = nil,
        caption: String? = nil,
        permalink: String? = nil,
        timestamp: String? = nil,
        thumbnailURL: String? = nil,
        childrenCount: Int? = nil
    ) {
        self.id = id
        self.mediaType = mediaType
        self.mediaProductType = mediaProductType
        self.caption = caption
        self.permalink = permalink
        self.timestamp = timestamp
        self.thumbnailURL = thumbnailURL
        self.childrenCount = childrenCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        mediaType = try c.decodeIfPresent(String.self, forKey: .mediaType) ?? "UNKNOWN"
        mediaProductType = try c.decodeIfPresent(String.self, forKey: .mediaProductType)
        caption = try c.decodeIfPresent(String.self, forKey: .caption)
        permalink = try c.decodeIfPresent(String.self, forKey: .permalink)
        timestamp = try c.decodeIfPresent(String.self, forKey: .timestamp)
        thumbnailURL = try c.decodeIfPresent(String.self, forKey: .thumbnailURL)
        if let children = try c.decodeIfPresent(ChildrenEnvelope.self, forKey: .children) {
            childrenCount = children.data?.count
        } else {
            childrenCount = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(mediaType, forKey: .mediaType)
        try c.encodeIfPresent(mediaProductType, forKey: .mediaProductType)
        try c.encodeIfPresent(caption, forKey: .caption)
        try c.encodeIfPresent(permalink, forKey: .permalink)
        try c.encodeIfPresent(timestamp, forKey: .timestamp)
        try c.encodeIfPresent(thumbnailURL, forKey: .thumbnailURL)
    }
}

public struct InstagramMediaPageDTO: Sendable, Equatable, Codable {
    public var data: [InstagramMediaDTO]
    public var nextCursor: String?
    public var hasMore: Bool

    public init(data: [InstagramMediaDTO], nextCursor: String?, hasMore: Bool) {
        self.data = data
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }
}

public struct InsightMetricDTO: Sendable, Equatable, Codable {
    public var name: String
    public var period: String
    public var values: [InsightValueDTO]
    public var title: String?
    public var description: String?
    /// Present when Meta returns `metric_type=total_value`.
    public var totalValue: InsightTotalValueDTO?

    public init(
        name: String,
        period: String,
        values: [InsightValueDTO],
        title: String? = nil,
        description: String? = nil,
        totalValue: InsightTotalValueDTO? = nil
    ) {
        self.name = name
        self.period = period
        self.values = values
        self.title = title
        self.description = description
        self.totalValue = totalValue
    }

    enum CodingKeys: String, CodingKey {
        case name, period, values, title, description
        case totalValue = "total_value"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        period = try c.decodeIfPresent(String.self, forKey: .period) ?? "day"
        values = try c.decodeIfPresent([InsightValueDTO].self, forKey: .values) ?? []
        title = try c.decodeIfPresent(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        totalValue = try c.decodeIfPresent(InsightTotalValueDTO.self, forKey: .totalValue)
    }

    /// Observed scalar for persistence — prefers total_value, else last time-series point. Never invents 0.
    public var resolvedValue: Double? {
        if let total = totalValue?.value { return total }
        return values.last?.value
    }
}

public struct InsightTotalValueDTO: Sendable, Equatable, Codable {
    public var value: Double?

    public init(value: Double?) {
        self.value = value
    }
}

public struct InsightValueDTO: Sendable, Equatable, Codable {
    public var value: Double?
    public var endTime: String?

    enum CodingKeys: String, CodingKey {
        case value
        case endTime = "end_time"
    }

    public init(value: Double?, endTime: String? = nil) {
        self.value = value
        self.endTime = endTime
    }
}

public actor InstagramGraphClient {
    private let configuration: AppConfiguration
    private let http: HTTPClient
    private let tokenProvider: @Sendable () async throws -> String

    public init(
        configuration: AppConfiguration,
        http: HTTPClient = URLSessionHTTPClient(),
        tokenProvider: @escaping @Sendable () async throws -> String
    ) {
        self.configuration = configuration
        self.http = http
        self.tokenProvider = tokenProvider
    }

    public func fetchMe() async throws -> InstagramAccountDTO {
        let token = try await tokenProvider()
        let data = try await get(path: "me", query: [
            "fields": "id,username,account_type",
            "access_token": token
        ])
        return try JSONDecoder().decode(InstagramAccountDTO.self, from: data)
    }

    public func fetchMedia(userID: String, limit: Int = 25) async throws -> [InstagramMediaDTO] {
        let token = try await tokenProvider()
        let data = try await get(path: "\(userID)/media", query: [
            "fields": "id,media_type,caption,permalink,timestamp",
            "limit": String(limit),
            "access_token": token
        ])
        struct Envelope: Decodable { let data: [InstagramMediaDTO] }
        return try JSONDecoder().decode(Envelope.self, from: data).data
    }

    public func fetchAccountInsights(
        userID: String,
        metrics: [String],
        period: String = "day",
        since: Date? = nil,
        until: Date? = nil
    ) async throws -> [InsightMetricDTO] {
        let plans = InstagramInsightsQueryBuilder.accountPlans(
            requestedMetrics: metrics,
            period: period,
            preferTimeSeriesForReach: false,
            since: since,
            until: until
        )
        var combined: [InsightMetricDTO] = []
        for plan in plans {
            let token = try await tokenProvider()
            var query = plan.queryItems()
            query["access_token"] = token
            let data = try await get(
                path: "\(userID)/insights",
                query: query,
                surface: .accountInsights
            )
            combined.append(contentsOf: try decodeInsights(data))
        }
        return combined
    }

    public func fetchMediaInsights(mediaID: String, metrics: [String]) async throws -> [InsightMetricDTO] {
        let plan = InstagramInsightsQueryBuilder.mediaPlan(metrics: metrics)
        let token = try await tokenProvider()
        var query = plan.queryItems()
        query["access_token"] = token
        // Media insights period is metric-specific; omit unless caller needs lifetime-style metrics.
        query.removeValue(forKey: "period")
        let data = try await get(path: "\(mediaID)/insights", query: query, surface: .mediaInsights)
        return try decodeInsights(data)
    }

    private func decodeInsights(_ data: Data) throws -> [InsightMetricDTO] {
        // Empty dataset means missing/unavailable — never invent zeros.
        if data.isEmpty { return [] }
        struct Envelope: Decodable { let data: [InsightMetricDTO]? }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        return envelope.data ?? []
    }

    private func get(
        path: String,
        query: [String: String],
        surface: InstagramDataSurface? = nil
    ) async throws -> Data {
        var components = URLComponents(
            url: configuration.instagramGraphBaseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else {
            throw AppError.validation("Invalid Graph URL")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = configuration.defaultRequestTimeout
        let (data, response) = try await http.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppError.network("Invalid response")
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8)
            if surface == .accountInsights || surface == .mediaInsights {
                throw InstagramGraphErrorClassifier.classifyInsightsFailure(
                    status: httpResponse.statusCode,
                    body: body
                )
            }
            throw ErrorClassifier.classifyHTTP(status: httpResponse.statusCode, body: body)
        }
        return data
    }
}
