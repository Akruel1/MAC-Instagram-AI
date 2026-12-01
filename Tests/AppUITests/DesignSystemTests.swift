import XCTest
import SwiftUI
import DesignSystem

final class DesignSystemTests: XCTestCase {
    func testAvailabilityKeepsConfirmedZeroSeparateFromPartialAndMissing() {
        XCTAssertEqual(StudioMetricReading.observed("0").displayText, "0")
        XCTAssertNil(StudioMetricReading.observed("0").availabilityText)
        XCTAssertEqual(StudioMetricReading.partial("0").availabilityText, "Partial data")
        XCTAssertEqual(StudioMetricReading.partial(nil).displayText, "—")
        XCTAssertNotEqual(StudioMetricReading.partial(nil).spokenValue, StudioMetricReading.missing.spokenValue)
        XCTAssertEqual(StudioMetricReading.missing.availabilityText, "No data")
    }

    func testAdaptiveColumnThresholdsIncludeInterItemSpacing() {
        XCTAssertEqual(StudioSpace.analyticsColumnCount(for: 451), 1)
        XCTAssertEqual(StudioSpace.analyticsColumnCount(for: 452), 2)
        XCTAssertEqual(StudioSpace.analyticsColumnCount(for: 683), 2)
        XCTAssertEqual(StudioSpace.analyticsColumnCount(for: 684), 3)
        XCTAssertEqual(StudioSpace.integrationsColumnCount(for: 575), 1)
        XCTAssertEqual(StudioSpace.integrationsColumnCount(for: 576), 2)
    }

    func testIncreasedContrastAndReducedMotion() {
        for scheme in [ColorScheme.light, .dark] {
            let increased = StudioPalette(scheme: scheme, contrast: .increased)
            XCTAssertNotEqual(increased.textTertiary, increased.textSecondary)
            XCTAssertGreaterThan(increased.focusOutlineWidth, StudioPalette(scheme: scheme).focusOutlineWidth)
        }
        XCTAssertNil(StudioMotion.reduced(true, StudioMotion.selection))
    }
}
