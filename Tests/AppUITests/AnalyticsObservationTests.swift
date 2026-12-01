import Foundation
import XCTest
import Instagram
@testable import AppUI

final class AnalyticsObservationTests: XCTestCase {
    func testLedgerRetainsRepeatedMetricNamesAndExactDuplicates() {
        let observedAt = Date(timeIntervalSince1970: 100)
        let account = ObservedMetric(
            name: "reach", value: 0, period: "day", completeness: .complete,
            provenance: "source", observedAt: observedAt
        )
        let media = ObservedMetric(
            name: "reach", value: nil, period: "day", completeness: .unavailable,
            provenance: "source", mediaId: "publication", observedAt: observedAt
        )
        var later = account
        later.observedAt = observedAt.addingTimeInterval(1)
        var otherSource = account
        otherSource.provenance = "other source"
        var otherPeriod = account
        otherPeriod.period = "lifetime"

        let metrics = Array(repeating: account, count: 10) + [media, later, otherSource, otherPeriod]
        let rows = AnalyticsObservation.rows(metrics)

        XCTAssertEqual(rows.map(\.metric), metrics)
        XCTAssertEqual(Set(rows.map(\.id)).count, metrics.count)
        XCTAssertEqual(rows.map(\.id), AnalyticsObservation.rows(metrics).map(\.id))
        XCTAssertEqual(rows[10].scope, "Media publication")
        XCTAssertTrue(rows[10].accessibilityDetails.contains("Unavailable"))
    }

    func testLedgerDistinguishesObservedZeroPartialAndMissing() {
        let complete = ObservedMetric(name: "reach", value: 0, period: "day", completeness: .complete, provenance: "source")
        var partial = complete
        partial.completeness = .partial
        var missing = complete
        missing.completeness = .missing
        let rows = AnalyticsObservation.rows([complete, partial, missing])

        XCTAssertEqual(rows.map(\.value), [Double.zero.formatted(), Double.zero.formatted(), "—"])
        XCTAssertEqual(rows.map(\.completeness), ["Complete", "Partial", "Missing"])
    }

    func testReportMustMatchTheLinkedAccountAndSelectedWindow() throws {
        let end = Date(timeIntervalSince1970: 1_700_000_000)
        let start = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -7, to: end))
        let report = AnalyticsReport(
            accountId: "current", periodStart: start, periodEnd: end,
            observedMetrics: [], missingMetrics: [], mediaRanking: []
        )

        XCTAssertTrue(AnalyticsObservation.matches(report, accountID: "current", days: 7))
        XCTAssertFalse(AnalyticsObservation.matches(report, accountID: "current", days: 14))
        XCTAssertFalse(AnalyticsObservation.matches(report, accountID: "previous", days: 7))
        XCTAssertFalse(AnalyticsObservation.matches(report, accountID: nil, days: 7))
    }
}
