import XCTest
@testable import Instagram
@testable import Core
@testable import Persistence

final class InstagramInsightsQueryTests: XCTestCase {
    func testAccountPlanRequiresTotalValueForInteractionMetrics() {
        let plans = InstagramInsightsQueryBuilder.accountPlans(
            requestedMetrics: ["reach", "views", "likes", "comments", "saves", "shares"]
        )
        XCTAssertEqual(plans.count, 1)
        let plan = plans[0]
        XCTAssertEqual(plan.metricType, .totalValue)
        XCTAssertEqual(plan.queryItems()["metric_type"], "total_value")
        XCTAssertTrue(plan.metrics.contains("views"))
        XCTAssertTrue(plan.metrics.contains("reach"))
        XCTAssertFalse(plan.metrics.contains("impressions"))
    }

    func testAccountPlanSplitsReachTimeSeriesWhenRequested() {
        let plans = InstagramInsightsQueryBuilder.accountPlans(
            requestedMetrics: ["reach", "views"],
            preferTimeSeriesForReach: true
        )
        XCTAssertEqual(plans.count, 2)
        let totals = plans.first { $0.metricType == .totalValue }
        let series = plans.first { $0.metricType == .timeSeries }
        XCTAssertEqual(totals?.metrics, ["views"])
        XCTAssertEqual(series?.metrics, ["reach"])
    }

    func testDeprecatedImpressionsDropped() {
        let plans = InstagramInsightsQueryBuilder.accountPlans(
            requestedMetrics: ["impressions", "likes"]
        )
        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans[0].metrics, ["likes"])
    }

    func testTotalValueFixtureDecodingAndPersistence() throws {
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/api/instagram_insights_total_value.json")
        let data = try Data(contentsOf: fixtureURL)
        struct Envelope: Decodable { let data: [InsightMetricDTO] }
        let insights = try JSONDecoder().decode(Envelope.self, from: data).data
        XCTAssertEqual(insights.count, 3)
        XCTAssertEqual(insights.first { $0.name == "views" }?.resolvedValue, 400)
        XCTAssertEqual(insights.first { $0.name == "likes" }?.resolvedValue, 42)
        XCTAssertTrue(insights.first { $0.name == "views" }?.values.isEmpty ?? false)

        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let engine = AnalyticsEngine(repository: repo)
        let observed = try engine.persistInsights(
            account: InstagramAccountRecord(id: "acc", username: "fixture"),
            media: nil,
            insights: insights,
            provenance: "fixture.total_value"
        )
        XCTAssertEqual(observed.first { $0.name == "views" }?.value, 400)
        XCTAssertEqual(observed.first { $0.name == "views" }?.completeness, .complete)
    }

    func testInsightsErrorClassifierDetectsMetricTypeRequirement() {
        let body = #"{"error":{"message":"metric_type=total_value is required for metric views","code":100,"type":"OAuthException"}}"#
        let error = InstagramGraphErrorClassifier.classifyInsightsFailure(status: 400, body: body)
        XCTAssertTrue(String(describing: error).localizedCaseInsensitiveContains("total_value"))
    }

    func testGraphClientSendsMetricTypeTotalValue() async throws {
        let fixture = try Data(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/api/instagram_insights_total_value.json"))
        let http = CapturingHTTPClient(response: (fixture, 200))
        let client = InstagramGraphClient(configuration: AppConfiguration(), http: http) { "token" }
        let metrics = try await client.fetchAccountInsights(
            userID: "1",
            metrics: ["views", "likes", "reach"]
        )
        XCTAssertEqual(metrics.count, 3)
        XCTAssertEqual(http.lastURL?.query?.contains("metric_type=total_value"), true)
        XCTAssertEqual(http.lastURL?.query?.contains("metric="), true)
    }
}

private final class CapturingHTTPClient: HTTPClient, @unchecked Sendable {
    var response: (Data, Int)
    var lastURL: URL?

    init(response: (Data, Int)) {
        self.response = response
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lastURL = request.url
        let http = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: response.1,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response.0, http)
    }
}
