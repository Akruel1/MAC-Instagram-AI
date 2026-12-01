import XCTest
@testable import Instagram
@testable import Persistence

final class ObservedMetricDisplayTests: XCTestCase {
    func testActualZeroMissingUnavailableUnsupportedLabels() {
        XCTAssertEqual(ObservedMetricDisplay.label(status: "actual_zero", value: 0), "0")
        XCTAssertEqual(ObservedMetricDisplay.label(status: "missing", value: nil), "—")
        XCTAssertEqual(ObservedMetricDisplay.label(status: "unavailable", value: nil), "Недоступно")
        XCTAssertEqual(ObservedMetricDisplay.label(status: "unsupported", value: nil), "Не поддерживается")
        XCTAssertFalse(ObservedMetricDisplay.shouldWarnForZero(status: "actual_zero"))
    }

    func testPreConversionSubcodeExplanation() {
        let text = ObservedMetricDisplay.explainMetaSubcode(2108006)
        XCTAssertNotNil(text)
        XCTAssertTrue(text!.contains("2108006"))
        XCTAssertTrue(text!.localizedCaseInsensitiveContains("профессиональн")
            || text!.localizedCaseInsensitiveContains("professional"))
    }

    func testCoverageSummary() {
        let summary = ObservedMetricDisplay.coverageSummary(
            examined: 10,
            successful: 1,
            failed: 9,
            failureReasons: ["expired_media": 9]
        )
        XCTAssertTrue(summary.contains("10"))
        XCTAssertTrue(summary.contains("1"))
        XCTAssertTrue(summary.contains("9"))
    }
}
