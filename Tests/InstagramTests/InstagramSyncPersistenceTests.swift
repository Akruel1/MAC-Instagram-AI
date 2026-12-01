import XCTest
@testable import Instagram
@testable import Core
@testable import Persistence

/// Sync-path persistence regressions (Graph decode → AnalyticsEngine → SQLite).
final class InstagramSyncPersistenceTests: XCTestCase {
    func testAccountInsightsSyncUpsertsParentAndIsIdempotent() throws {
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/api/instagram_insights_total_value.json")
        let data = try Data(contentsOf: fixtureURL)
        struct Envelope: Decodable { let data: [InsightMetricDTO] }
        let insights = try JSONDecoder().decode(Envelope.self, from: data).data

        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let engine = AnalyticsEngine(repository: repo)
        let account = InstagramAccountRecord(id: "17841400000000000", username: "live_fixture", accountType: "BUSINESS")

        let first = try engine.persistInsights(
            account: account,
            media: nil,
            insights: insights,
            provenance: "instagram.unified.graph.facebook"
        )
        let second = try engine.persistInsights(
            account: account,
            media: nil,
            insights: insights,
            provenance: "instagram.unified.graph.facebook"
        )

        XCTAssertEqual(first.count, insights.count)
        XCTAssertEqual(second.count, insights.count)
        XCTAssertEqual(try repo.account(id: account.id)?.username, "live_fixture")
        let stored = try repo.metrics(accountId: account.id, since: nil, until: nil)
        XCTAssertEqual(stored.count, insights.count)
        XCTAssertFalse(stored.contains(where: { $0.metricValue == 0 && $0.completeness == .complete && $0.metricName == "missing" }))
    }

    func testSyncDoesNotInventZeroForUnavailableValues() throws {
        let db = try DatabaseManager.inMemory()
        let engine = AnalyticsEngine(repository: InstagramRepository(db: db))
        let insights = [
            InsightMetricDTO(name: "views", period: "day", values: [], title: nil, description: nil, totalValue: nil)
        ]
        let observed = try engine.persistInsights(
            account: InstagramAccountRecord(id: "acc", username: "u"),
            media: nil,
            insights: insights,
            provenance: "test"
        )
        XCTAssertNil(observed.first?.value)
        XCTAssertEqual(observed.first?.completeness, .missing)
    }
}
