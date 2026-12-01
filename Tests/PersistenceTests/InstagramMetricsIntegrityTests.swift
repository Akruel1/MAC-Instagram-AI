import XCTest
@testable import Persistence
@testable import Core

final class InstagramMetricsIntegrityTests: XCTestCase {
    func testInsertMetricWithoutParentAccountFailsFK() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        XCTAssertThrowsError(
            try repo.insertMetric(
                InstagramMetricRecord(
                    accountId: "missing-account",
                    mediaId: nil,
                    metricName: "views",
                    metricValue: 1,
                    period: "day",
                    provenance: "test",
                    completeness: .complete
                )
            )
        )
    }

    func testPersistBatchCreatesParentThenMetrics() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let account = InstagramAccountRecord(id: "acc-1", username: "studio")
        try repo.persistInsightBatch(
            account: account,
            media: nil,
            metrics: [
                InstagramMetricRecord(
                    accountId: "acc-1",
                    mediaId: nil,
                    metricName: "views",
                    metricValue: 10,
                    period: "day",
                    provenance: "test",
                    completeness: .complete
                )
            ]
        )
        XCTAssertEqual(try repo.account(id: "acc-1")?.username, "studio")
        XCTAssertEqual(try repo.metrics(accountId: "acc-1", since: nil, until: nil).count, 1)
    }

    func testAccountIdMismatchRejected() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        XCTAssertThrowsError(
            try repo.persistInsightBatch(
                account: InstagramAccountRecord(id: "acc-a", username: "a"),
                media: nil,
                metrics: [
                    InstagramMetricRecord(
                        accountId: "acc-b",
                        mediaId: nil,
                        metricName: "likes",
                        metricValue: 1,
                        period: "day",
                        provenance: "test",
                        completeness: .complete
                    )
                ]
            )
        )
    }

    func testMediaOwnershipMismatchRejected() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        try repo.upsertAccount(InstagramAccountRecord(id: "acc-a", username: "a"))
        try repo.upsertAccount(InstagramAccountRecord(id: "acc-b", username: "b"))
        try repo.upsertMedia(
            InstagramMediaRecord(id: "media-b", accountId: "acc-b", mediaType: "IMAGE")
        )
        XCTAssertThrowsError(
            try repo.persistInsightBatch(
                account: InstagramAccountRecord(id: "acc-a", username: "a"),
                media: nil,
                metrics: [
                    InstagramMetricRecord(
                        accountId: "acc-a",
                        mediaId: "media-b",
                        metricName: "likes",
                        metricValue: 3,
                        period: "lifetime",
                        provenance: "test",
                        completeness: .complete
                    )
                ]
            )
        )
    }

    func testMissingMediaParentRejectedWithoutDisablingFK() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        XCTAssertThrowsError(
            try repo.persistInsightBatch(
                account: InstagramAccountRecord(id: "acc-1", username: "u"),
                media: nil,
                metrics: [
                    InstagramMetricRecord(
                        accountId: "acc-1",
                        mediaId: "no-such-media",
                        metricName: "views",
                        metricValue: 1,
                        period: "lifetime",
                        provenance: "test",
                        completeness: .complete
                    )
                ]
            )
        )
        // Account may be written only if transaction commits — batch must roll back entirely.
        XCTAssertNil(try repo.account(id: "acc-1"))
        XCTAssertEqual(try repo.metrics(accountId: "acc-1", since: nil, until: nil).count, 0)
    }

    func testRepeatedSyncIsIdempotentForAccountInsights() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let account = InstagramAccountRecord(id: "acc-1", username: "u")
        let metric = { (value: Double) in
            InstagramMetricRecord(
                accountId: "acc-1",
                mediaId: nil,
                metricName: "views",
                metricValue: value,
                period: "day",
                provenance: "sync",
                completeness: .complete
            )
        }
        try repo.persistInsightBatch(account: account, media: nil, metrics: [metric(10)])
        try repo.persistInsightBatch(account: account, media: nil, metrics: [metric(42)])
        let rows = try repo.metrics(accountId: "acc-1", since: nil, until: nil)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.metricValue, 42)
    }

    func testPartialBatchRollsBack() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let account = InstagramAccountRecord(id: "acc-1", username: "u")
        XCTAssertThrowsError(
            try repo.persistInsightBatch(
                account: account,
                media: nil,
                metrics: [
                    InstagramMetricRecord(
                        accountId: "acc-1",
                        mediaId: nil,
                        metricName: "views",
                        metricValue: 9,
                        period: "day",
                        provenance: "sync",
                        completeness: .complete
                    ),
                    InstagramMetricRecord(
                        accountId: "acc-1",
                        mediaId: "ghost-media",
                        metricName: "likes",
                        metricValue: 1,
                        period: "day",
                        provenance: "sync",
                        completeness: .complete
                    )
                ]
            )
        )
        XCTAssertNil(try repo.account(id: "acc-1"))
        XCTAssertEqual(try repo.metrics(accountId: "acc-1", since: nil, until: nil).count, 0)
    }

    func testMediaScopedReplaceDoesNotClearAccountInsights() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let account = InstagramAccountRecord(id: "acc-1", username: "u")
        try repo.persistInsightBatch(
            account: account,
            media: nil,
            metrics: [
                InstagramMetricRecord(
                    accountId: "acc-1",
                    mediaId: nil,
                    metricName: "reach",
                    metricValue: 100,
                    period: "day",
                    provenance: "account",
                    completeness: .complete
                )
            ]
        )
        let media = InstagramMediaRecord(id: "m1", accountId: "acc-1", mediaType: "IMAGE")
        try repo.persistInsightBatch(
            account: account,
            media: media,
            metrics: [
                InstagramMetricRecord(
                    accountId: "acc-1",
                    mediaId: "m1",
                    metricName: "likes",
                    metricValue: 5,
                    period: "lifetime",
                    provenance: "media",
                    completeness: .complete
                )
            ]
        )
        let all = try repo.metrics(accountId: "acc-1", since: nil, until: nil)
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all.filter { $0.mediaId == nil }.count, 1)
        XCTAssertEqual(all.filter { $0.mediaId == "m1" }.count, 1)
    }

    func testNullMetricValuePreservedObservedOnly() throws {
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        try repo.persistInsightBatch(
            account: InstagramAccountRecord(id: "acc-1", username: "u"),
            media: nil,
            metrics: [
                InstagramMetricRecord(
                    accountId: "acc-1",
                    mediaId: nil,
                    metricName: "saves",
                    metricValue: nil,
                    period: "day",
                    provenance: "sync",
                    completeness: .unavailable
                )
            ]
        )
        let row = try repo.metrics(accountId: "acc-1", since: nil, until: nil).first
        XCTAssertNil(row?.metricValue)
        XCTAssertEqual(row?.completeness, .unavailable)
    }
}
