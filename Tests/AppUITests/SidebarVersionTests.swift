import XCTest
@testable import AppUI

final class SidebarVersionTests: XCTestCase {
    func testVersionLabelReadsBundleVersionDynamically() {
        XCTAssertEqual(
            SidebarVersionLabel.value(from: ["CFBundleShortVersionString": "0.4.1"]),
            "0.4.1"
        )
        XCTAssertEqual(
            SidebarVersionLabel.value(from: ["CFBundleShortVersionString": "12.7"]),
            "12.7"
        )
    }

    func testVersionLabelIsAbsentWhenBundleMetadataIsMissingOrBlank() {
        XCTAssertNil(SidebarVersionLabel.value(from: [:]))
        XCTAssertNil(SidebarVersionLabel.value(from: ["CFBundleShortVersionString": "  "]))
    }
}
