import Foundation
import XCTest
import Instagram
import Persistence
@testable import AppUI

final class AnalyticsDashboardDataTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testSingleObservationMapsToSnapshotAndNotHistoricalSeries() {
        let metric = observation("reach", value: 120, at: 10)
        let dashboard = makeDashboard([metric])

        XCTAssertEqual(dashboard.latestMetric(for: reach)?.value, 120)
        XCTAssertEqual(dashboard.snapshots(for: reach).count, 1)
    }

    func testMissingValueRemainsDistinctFromConfirmedZero() {
        let zero = observation("likes", value: 0, at: 10)
        let missing = observation("reach", value: nil, at: 10, completeness: .missing)
        let dashboard = makeDashboard([zero, missing])

        XCTAssertEqual(dashboard.latestMetric(for: likes)?.value, 0)
        XCTAssertNil(dashboard.latestMetric(for: reach))
        XCTAssertTrue(dashboard.snapshots(for: reach).isEmpty)
    }

    func testPartialWithoutValueRemainsPartialInsteadOfBecomingMissing() {
        let partial = observation("reach", value: nil, at: 10, completeness: .partial)

        XCTAssertEqual(makeDashboard([partial]).latestMetric(for: reach)?.completeness, .partial)
        XCTAssertNil(makeDashboard([partial]).latestMetric(for: reach)?.value)
    }

    func testHistoricalSeriesPreservesActualCaptureDatesAndSortOrder() {
        let later = observation("reach", value: 20, at: 20)
        let earlier = observation("reach", value: 10, at: 10)
        let dashboard = makeDashboard([later, earlier])

        XCTAssertEqual(dashboard.snapshots(for: reach).map { $0.value }, [10, 20])
        XCTAssertEqual(dashboard.snapshots(for: reach).map { $0.date }, [earlier.observedAt, later.observedAt])
    }

    func testRepeatedSameTimestampSnapshotsAreNotSummed() {
        let first = observation("reach", value: 20, at: 10)
        let duplicate = observation("reach", value: 20, at: 10)
        let dashboard = makeDashboard([first, duplicate])

        XCTAssertEqual(dashboard.snapshots(for: reach).count, 1)
        XCTAssertEqual(dashboard.snapshots(for: reach).first?.value, 20)
    }

    func testDateRangeFiltersSnapshotsByObservationTimestamp() {
        let inRange = observation("reach", value: 15, at: 10)
        let outOfRange = observation("reach", value: 90, at: -100_000)
        let dashboard = makeDashboard([inRange, outOfRange])

        XCTAssertEqual(dashboard.snapshots(for: reach).map { $0.value }, [15])
    }

    func testMediaScopedMetricsDoNotLeakIntoAccountKPIs() {
        let mediaReach = observation("reach", value: 900, at: 10, mediaID: "media-1")
        let dashboard = makeDashboard([mediaReach])

        XCTAssertNil(dashboard.latestMetric(for: reach))
        XCTAssertEqual(dashboard.mediaPoints(metricName: "reach").map { $0.value }, [900])
    }

    func testEngagementRequiresMatchingPeriodProvenanceAndSnapshot() {
        let rows = [
            observation("likes", value: 5, at: 10),
            observation("comments", value: 2, at: 10),
            observation("saves", value: 1, at: 10),
            observation("shares", value: 1, at: 10)
        ]
        guard case .available(let slices) = makeDashboard(rows).engagement else {
            return XCTFail("Expected a comparable interaction composition")
        }
        XCTAssertEqual(slices.map { $0.value }.reduce(0, +), 9)

        let incompatible = rows.map { row -> ObservedMetric in
            var value = row
            if value.name == "shares" { value.period = "lifetime" }
            return value
        }
        guard case .partial = makeDashboard(incompatible).engagement else {
            return XCTFail("Incompatible source periods must not be combined")
        }
    }

    func testPartialEngagementAndConfirmedZeroAreDistinct() {
        let partial = [
            observation("likes", value: 5, at: 10),
            observation("comments", value: 2, at: 10),
            observation("saves", value: nil, at: 10, completeness: .missing),
            observation("shares", value: 1, at: 10)
        ]
        guard case .partial = makeDashboard(partial).engagement else {
            return XCTFail("Missing interaction component must produce partial state")
        }

        let zeros = ["likes", "comments", "saves", "shares"].map {
            observation($0, value: 0, at: 10)
        }
        guard case .zero = makeDashboard(zeros).engagement else {
            return XCTFail("Four observed zeros must remain a confirmed zero")
        }
    }

    func testEngagementRateRequiresComparableReachAndInteractionSnapshot() {
        let comparable = [
            observation("reach", value: 100, at: 10),
            observation("likes", value: 5, at: 10),
            observation("comments", value: 2, at: 10),
            observation("saves", value: 1, at: 10),
            observation("shares", value: 2, at: 10)
        ]
        XCTAssertEqual(makeDashboard(comparable).engagementRatePercent, 10)

        let mismatched = comparable.map { metric -> ObservedMetric in
            var copy = metric
            if copy.name == "reach" { copy.period = "lifetime" }
            return copy
        }
        XCTAssertNil(makeDashboard(mismatched).engagementRatePercent)
    }

    func testEngagementRateAcceptsConfirmedZeroButRejectsPartialReach() {
        let allZero = ["likes", "comments", "saves", "shares"].map {
            observation($0, value: 0, at: 10)
        } + [observation("reach", value: 50, at: 10)]
        XCTAssertEqual(makeDashboard(allZero).engagementRatePercent, 0)

        let partialReach = [
            observation("likes", value: 1, at: 10),
            observation("comments", value: 1, at: 10),
            observation("saves", value: 1, at: 10),
            observation("shares", value: 1, at: 10),
            observation("reach", value: 50, at: 10, completeness: .partial)
        ]
        XCTAssertNil(makeDashboard(partialReach).engagementRatePercent)
    }

    func testEmptyReportProducesNoChartData() {
        let dashboard = makeDashboard([])

        XCTAssertNil(dashboard.latestMetric(for: reach))
        XCTAssertTrue(dashboard.snapshots(for: reach).isEmpty)
        XCTAssertTrue(dashboard.mediaPoints(metricName: "reach").isEmpty)
        guard case .unavailable = dashboard.engagement else {
            return XCTFail("Empty report should be unavailable")
        }
    }

    private var reach: AnalyticsDashboardData.Metric { AnalyticsDashboardData.metrics.first { $0.id == "reach" }! }
    private var likes: AnalyticsDashboardData.Metric { AnalyticsDashboardData.metrics.first { $0.id == "likes" }! }

    private func observation(
        _ name: String,
        value: Double?,
        at offset: TimeInterval,
        completeness: MetricCompleteness = .complete,
        mediaID: String? = nil
    ) -> ObservedMetric {
        ObservedMetric(
            name: name, value: value, period: "day", completeness: completeness,
            provenance: "instagram.graph.live", mediaId: mediaID,
            observedAt: start.addingTimeInterval(offset)
        )
    }

    private func makeDashboard(_ metrics: [ObservedMetric]) -> AnalyticsDashboardData {
        let report = AnalyticsReport(
            accountId: "account-1",
            periodStart: start,
            periodEnd: start.addingTimeInterval(30),
            observedMetrics: metrics,
            missingMetrics: [],
            mediaRanking: []
        )
        return AnalyticsDashboardData(report: report)
    }
}
