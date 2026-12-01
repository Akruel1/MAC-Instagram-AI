import XCTest
@testable import Instagram
@testable import Core
@testable import Persistence

final class InstagramMediaInsightsCompatibilityTests: XCTestCase {
    func testCompatibilityMatrixCoversFeedReelsStory() {
        XCTAssertTrue(InstagramMediaInsightsCatalog.isCompatible("likes", product: .feed))
        XCTAssertTrue(InstagramMediaInsightsCatalog.isCompatible("likes", product: .reels))
        XCTAssertFalse(InstagramMediaInsightsCatalog.isCompatible("likes", product: .story))
        XCTAssertTrue(InstagramMediaInsightsCatalog.isCompatible("replies", product: .story))
        XCTAssertFalse(InstagramMediaInsightsCatalog.isCompatible("replies", product: .feed))
        XCTAssertFalse(InstagramMediaInsightsCatalog.isCompatible("impressions", product: .feed))
        XCTAssertFalse(InstagramMediaInsightsCatalog.isCompatible("total_likes", product: .reels))
        XCTAssertEqual(InstagramMediaInsightsCatalog.compatibilityMatrixRows.count, 4)
    }

    func testMediaPlanOmitsPeriodAndMetricType() {
        let plan = InstagramInsightsQueryBuilder.mediaPlan(metrics: ["reach", "likes", "views"])
        let query = plan.queryItems()
        XCTAssertEqual(query["metric"], "reach,likes,views")
        XCTAssertNil(query["period"])
        XCTAssertNil(query["metric_type"])
        XCTAssertTrue(plan.signature.contains("auto_lifetime"))
    }

    func testMediaAttemptPlansNarrowOnFallback() {
        let plans = InstagramInsightsQueryBuilder.mediaAttemptPlans(
            product: .feed,
            requestedMetrics: nil
        )
        XCTAssertGreaterThanOrEqual(plans.count, 2)
        XCTAssertEqual(plans.first?.metrics, InstagramMediaInsightsCatalog.feedMetrics)
        XCTAssertEqual(plans.last?.metrics, ["reach"])
        // Each subsequent plan must be strictly smaller (never widen after failure).
        for index in 1..<plans.count {
            XCTAssertLessThan(plans[index].metrics.count, plans[index - 1].metrics.count)
            XCTAssertTrue(Set(plans[index].metrics).isSubset(of: Set(plans[0].metrics)))
        }
        for plan in plans {
            XCTAssertNil(plan.queryItems()["period"])
            XCTAssertNil(plan.queryItems()["metric_type"])
        }

        let reachOnly = InstagramInsightsQueryBuilder.mediaAttemptPlans(
            product: .feed,
            requestedMetrics: ["reach"]
        )
        XCTAssertEqual(reachOnly.count, 1)
        XCTAssertEqual(reachOnly.first?.metrics, ["reach"])
    }

    func testProductTypeUsesMediaProductTypeOverMediaType() {
        XCTAssertEqual(
            InstagramMediaInsightsCatalog.productType(mediaType: "VIDEO", mediaProductType: "REELS"),
            .reels
        )
        XCTAssertEqual(
            InstagramMediaInsightsCatalog.productType(mediaType: "IMAGE", mediaProductType: "FEED"),
            .feed
        )
        XCTAssertEqual(
            InstagramMediaInsightsCatalog.productType(mediaType: "CAROUSEL_ALBUM", mediaProductType: nil),
            .feed
        )
        XCTAssertEqual(
            InstagramMediaInsightsCatalog.productType(mediaType: "IMAGE", mediaProductType: "STORY"),
            .story
        )
    }

    func testInvalidParameterClassifiedNotAsAuth() {
        let body = #"{"error":{"message":"(#100) Invalid parameter","type":"OAuthException","code":100,"fbtrace_id":"AbCd123"}}"#
        let diagnostics = InstagramGraphErrorClassifier.diagnose(
            status: 400,
            body: body,
            surface: .mediaInsights,
            endpoint: "GET /1799…insights",
            mediaID: "17991234567890123",
            mediaType: "IMAGE",
            mediaProductType: "FEED",
            requestedMetrics: ["reach", "views"],
            queryParameters: ["metric": "reach,views", "period": "lifetime"]
        )
        XCTAssertEqual(diagnostics.kind, .invalidParameter)
        XCTAssertEqual(diagnostics.metaCode, 100)
        XCTAssertEqual(diagnostics.fbtraceId, "AbCd123")
        XCTAssertEqual(diagnostics.mediaIdMasked, "1799…0123")
        let error = InstagramGraphErrorClassifier.appError(from: diagnostics)
        XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("invalid_parameter"))
        XCTAssertFalse(error.localizedDescription.localizedCaseInsensitiveContains("Authorization error"))
    }

    func testUnifiedClientOmitsPeriodForMediaInsights() async throws {
        let http = MediaInsightsHTTPClient()
        http.queue = [
            (Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":11}}]}"#.utf8), 200)
        ]
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        let insights = try await client.fetchMediaInsights(mediaID: "m1", metrics: ["reach", "likes"])
        XCTAssertEqual(insights.first?.resolvedValue, 11)
        let body = http.lastBody ?? ""
        XCTAssertTrue(body.contains("\"metric\""))
        XCTAssertFalse(body.contains("\"period\""), body)
        XCTAssertFalse(body.contains("metric_type"), body)
        XCTAssertFalse(body.contains("lifetime"), body)
    }

    func testImageInsightsSuccess() async throws {
        let service = try makeService(queue: [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/1"}"#.utf8), 200),
            (Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":9}},{"name":"likes","period":"lifetime","total_value":{"value":2}}]}"#.utf8), 200)
        ])
        let result = try await service.getMediaInsights(mediaID: "m1", metrics: ["reach", "likes"])
        XCTAssertEqual(result.data?.productClass, "FEED")
        XCTAssertEqual(result.data?.metrics.first(where: { $0.name == "reach" })?.value, 9)
        XCTAssertNil(result.data?.failureKind)
    }

    func testReelsInsightsUsesReelsMetricSet() async throws {
        let http = MediaInsightsHTTPClient()
        http.queue = [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"{"id":"m2","media_type":"VIDEO","media_product_type":"REELS","permalink":"https://ig/2"}"#.utf8), 200),
            (Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":50}}]}"#.utf8), 200)
        ]
        let service = try makeService(http: http)
        _ = try await service.getMediaInsights(mediaID: "m2", metrics: ["reach", "replies"])
        let body = http.lastBody ?? ""
        XCTAssertTrue(body.contains("reach"))
        XCTAssertFalse(body.contains("replies"), "replies unsupported on REELS must not be requested")
    }

    func testCarouselNotesAndParentFetch() async throws {
        let service = try makeService(queue: [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"{"id":"m3","media_type":"CAROUSEL_ALBUM","media_product_type":"FEED","permalink":"https://ig/3"}"#.utf8), 200),
            (Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":3}}]}"#.utf8), 200)
        ])
        let result = try await service.getMediaInsights(mediaID: "m3", metrics: ["reach"])
        XCTAssertTrue(result.notes.contains(where: { $0.localizedCaseInsensitiveContains("Carousel") }))
        XCTAssertEqual(result.data?.metrics.first?.value, 3)
    }

    func testStoryUnsupportedLikesFiltered() {
        let filtered = InstagramMediaInsightsCatalog.filterRequested(
            ["reach", "likes", "replies", "navigation"],
            for: .story
        )
        XCTAssertEqual(Set(filtered.supported), Set(["reach", "replies", "navigation"]))
        XCTAssertTrue(filtered.unsupported.contains("likes"))
    }

    func testStoryExplicitNavigationAllowedByMatrix() {
        XCTAssertTrue(InstagramMediaInsightsCatalog.isCompatible("navigation", product: .story))
        let filtered = InstagramMediaInsightsCatalog.filterRequested(["navigation"], for: .story)
        XCTAssertEqual(filtered.supported, ["navigation"])
    }

    func testUnsupportedMetricsMarkedNotFabricated() async throws {
        let service = try makeService(queue: [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/1"}"#.utf8), 200),
            (Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":1}}]}"#.utf8), 200)
        ])
        let result = try await service.getMediaInsights(
            mediaID: "m1",
            metrics: ["reach", "impressions", "total_likes"]
        )
        XCTAssertTrue(result.data?.unsupportedMetrics.contains("impressions") == true)
        XCTAssertEqual(result.data?.metrics.first(where: { $0.name == "impressions" })?.status, "unsupported")
        XCTAssertNil(result.data?.metrics.first(where: { $0.name == "impressions" })?.value)
    }

    func testEmptyInsightsNotZero() async throws {
        let service = try makeService(queue: [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/1"}"#.utf8), 200),
            (Data(#"{"data":[]}"#.utf8), 200)
        ])
        let result = try await service.getMediaInsights(mediaID: "m1", metrics: ["reach"])
        XCTAssertNil(result.data?.metrics.first?.value)
        XCTAssertNotEqual(result.data?.metrics.first?.status, "actual_zero")
    }

    func testGraph100FallsBackThenSucceeds() async throws {
        let fail = Data(#"{"error":{"message":"(#100) Invalid parameter","code":100,"fbtrace_id":"t1"}}"#.utf8)
        let ok = Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":7}}]}"#.utf8)
        let service = try makeService(queue: [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/1"}"#.utf8), 200),
            (fail, 400), // full set
            (fail, 400), // core set
            (ok, 200)    // minimal reach
        ])
        let result = try await service.getMediaInsights(mediaID: "m1", metrics: nil)
        XCTAssertEqual(result.data?.metrics.first(where: { $0.name == "reach" })?.value, 7)
        XCTAssertNil(result.data?.failureKind)
        XCTAssertTrue(result.notes.contains(where: { $0.contains("Partial metric set") || $0.contains("narrower") }))
    }

    func testCompareSuppressesRepeatedInvalidParameter() async throws {
        let fail = Data(#"{"error":{"message":"(#100) Invalid parameter","code":100}}"#.utf8)
        let identity = Data(#"{"id":"acc1","username":"studio"}"#.utf8)
        // reach-only → one plan per media. After m1 fails, m2/m3 are suppressed (media fetch only).
        let service = try makeService(queue: [
            (identity, 200),
            (Data(#"{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/m1"}"#.utf8), 200),
            (fail, 400),
            (Data(#"{"id":"m2","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/m2"}"#.utf8), 200),
            (Data(#"{"id":"m3","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/m3"}"#.utf8), 200)
        ])
        let summary = try await service.compareMedia(mediaIDs: ["m1", "m2", "m3"], metrics: ["reach"])
        XCTAssertEqual(summary.data?.totalMediaExamined, 3)
        XCTAssertEqual(summary.data?.successfulMedia, 0)
        XCTAssertEqual(summary.data?.failedMedia, 3)
        XCTAssertTrue(summary.data?.suppressedRepeatedFailures == true)
        XCTAssertTrue((summary.data?.failureReasons["invalid_parameter"] ?? 0) >= 1)
        XCTAssertTrue((summary.data?.failureReasons["suppressed_repeated_invalid_parameter"] ?? 0) >= 1)
        XCTAssertTrue(summary.notes.contains(where: {
            $0.localizedCaseInsensitiveContains("fail-fast") || $0.localizedCaseInsensitiveContains("suppressed")
        }))
    }

    func testRankIncompleteCoverageNoFabrication() async throws {
        let fail = Data(#"{"error":{"message":"(#100) Invalid parameter","code":100}}"#.utf8)
        let ok = Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":40}}]}"#.utf8)
        let list = Data(#"""
        {"data":[
          {"id":"good","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/g","timestamp":"2024-01-01T00:00:00+0000"},
          {"id":"bad","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/b","timestamp":"2024-01-02T00:00:00+0000"}
        ],"paging":{"cursors":{}}}
        """#.utf8)
        // reach-only → single plan each
        let service = try makeService(queue: [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (list, 200),
            (ok, 200),
            (fail, 400)
        ])
        let ranked = try await service.rankMedia(metric: "reach", limit: 5)
        XCTAssertEqual(ranked.data?.ranked.count, 1)
        XCTAssertEqual(ranked.data?.ranked.first?.metricValue, 40)
        XCTAssertEqual(ranked.data?.successfulInsights, 1)
        XCTAssertGreaterThanOrEqual(ranked.data?.failedInsights ?? 0, 1)
        XCTAssertLessThan(ranked.data?.coveragePercent ?? 100, 100)
    }

    func testPartialSuccessKeepsObservedMetrics() async throws {
        let fail = Data(#"{"error":{"message":"(#100) Invalid parameter","code":100}}"#.utf8)
        let coreOK = Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":5}},{"name":"likes","period":"lifetime","total_value":{"value":0}}]}"#.utf8)
        let service = try makeService(queue: [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/1"}"#.utf8), 200),
            (fail, 400),
            (coreOK, 200)
        ])
        let result = try await service.getMediaInsights(mediaID: "m1", metrics: nil)
        XCTAssertEqual(result.data?.metrics.first(where: { $0.name == "reach" })?.value, 5)
        XCTAssertEqual(result.data?.metrics.first(where: { $0.name == "likes" })?.status, "actual_zero")
        XCTAssertNil(result.data?.failureKind)
    }

    // MARK: - Helpers

    private func makeService(queue: [(Data, Int)]) throws -> InstagramIntelligenceService {
        let http = MediaInsightsHTTPClient()
        http.queue = queue
        return try makeService(http: http)
    }

    private func makeService(http: MediaInsightsHTTPClient) throws -> InstagramIntelligenceService {
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        return InstagramIntelligenceService(
            client: client,
            repository: repo,
            analytics: AnalyticsEngine(repository: repo)
        )
    }
}

private final class MediaInsightsHTTPClient: HTTPClient, @unchecked Sendable {
    var queue: [(Data, Int)] = []
    var lastBody: String?

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lastBody = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }
        guard !queue.isEmpty else { throw AppError.network("exhausted fixtures") }
        let pair = queue.removeFirst()
        let http = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: pair.1,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (pair.0, http)
    }
}
