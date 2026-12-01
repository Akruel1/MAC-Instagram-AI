import Foundation
import XCTest
import Instagram
@testable import AppUI

final class OverviewTests: XCTestCase {
    func testOverviewUsesLatestAccountObservationWithoutMixingInMedia() {
        let earlier = Date(timeIntervalSince1970: 100)
        let latest = Date(timeIntervalSince1970: 200)
        let mediaDate = Date(timeIntervalSince1970: 250)
        let metrics = [
            ObservedMetric(name: "reach", value: 8, period: "day", completeness: .complete,
                           provenance: "meta", observedAt: earlier),
            ObservedMetric(name: "reach", value: 0, period: "day", completeness: .complete,
                           provenance: "meta", observedAt: latest),
            ObservedMetric(name: "reach", value: 42, period: "lifetime", completeness: .complete,
                           provenance: "meta", mediaId: "publication", observedAt: mediaDate),
            ObservedMetric(name: "likes", value: 12, period: "lifetime", completeness: .complete,
                           provenance: "meta", mediaId: "publication", observedAt: mediaDate)
        ]

        let cards = OverviewMetric.cards(from: report(metrics))

        XCTAssertEqual(cards.map(\.id), ["reach"])
        XCTAssertEqual(cards.first?.metric.observedAt, latest)
        XCTAssertEqual(cards.first?.reading, .observed(Double.zero.formatted()))
    }

    func testOverviewDistinguishesPartialAndUnavailableObservations() {
        let metrics = [
            ObservedMetric(name: "reach", value: 0, period: "day", completeness: .partial,
                           provenance: "meta"),
            ObservedMetric(name: "views", value: nil, period: "day", completeness: .unavailable,
                           provenance: "meta")
        ]

        let cards = OverviewMetric.cards(from: report(metrics))

        XCTAssertEqual(cards.map(\.reading), [.partial(Double.zero.formatted()), .missing])
        XCTAssertEqual(cards.last?.detail, "Unavailable · Source period: day")
    }

    private func report(_ metrics: [ObservedMetric]) -> AnalyticsReport {
        AnalyticsReport(
            accountId: "connected-account",
            periodStart: Date(timeIntervalSince1970: 0),
            periodEnd: Date(timeIntervalSince1970: 300),
            observedMetrics: metrics,
            missingMetrics: [],
            mediaRanking: []
        )
    }
}
