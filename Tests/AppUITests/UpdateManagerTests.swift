import Foundation
import XCTest
@testable import AppUI

final class UpdateManagerTests: XCTestCase {
    func testConfiguredUpdaterRequiresExactProductionFeed() {
        XCTAssertNotNil(UpdateConfiguration(infoDictionary: validInfo))

        for feed in [
            "http://akruel1.github.io/MAC-Instagram-AI/appcast.xml",
            "https://updates.example.com/MAC-Instagram-AI/appcast.xml",
            "https://akruel1.github.io/another-project/appcast.xml",
            "https://akruel1.github.io/MAC-Instagram-AI/appcast.xml?channel=other"
        ] {
            var info = validInfo
            info["SUFeedURL"] = feed
            XCTAssertNil(UpdateConfiguration(infoDictionary: info), feed)
        }
    }

    func testMissingOrInvalidPublicKeyDisablesUpdates() {
        var info = validInfo
        info.removeValue(forKey: "SUPublicEDKey")
        XCTAssertNil(UpdateConfiguration(infoDictionary: info))

        for key in ["", "bad key", Data(repeating: 42, count: 31).base64EncodedString(),
                    Data(repeating: 42, count: 33).base64EncodedString()] {
            info["SUPublicEDKey"] = key
            XCTAssertNil(UpdateConfiguration(infoDictionary: info))
        }
    }

    func testSignedFeedAndManualInstallationAreRequired() {
        for flag in ["SURequireSignedFeed", "SUVerifyUpdateBeforeExtraction",
                     "SUSignedFeedFailureExpirationInterval", "SUAllowsAutomaticUpdates",
                     "SUEnableAutomaticChecks"] {
            var info = validInfo
            info.removeValue(forKey: flag)
            XCTAssertNil(UpdateConfiguration(infoDictionary: info), flag)
        }

        var info = validInfo
        info["SUSignedFeedFailureExpirationInterval"] = 20 * 86_400
        XCTAssertNil(UpdateConfiguration(infoDictionary: info))

        info = validInfo
        info["SUAllowsAutomaticUpdates"] = true
        XCTAssertNil(UpdateConfiguration(infoDictionary: info))
    }

    @MainActor
    func testUnconfiguredUpdaterDoesNotStartOrReportAnyUpdateStatus() {
        let manager = UpdateManager(bundle: Bundle(for: Self.self))

        manager.start()
        manager.start()
        manager.checkForUpdates()
        manager.setAutomaticChecksEnabled(true)

        XCTAssertEqual(manager.state, .notConfigured)
        XCTAssertFalse(manager.canCheckForUpdates)
        XCTAssertFalse(manager.automaticChecksEnabled)
        XCTAssertNil(manager.lastUpdateCheckDate)
        XCTAssertNil(manager.lastSuccessfulCheck)
    }

    private var validInfo: [String: Any] {
        [
            "SUFeedURL": "https://akruel1.github.io/MAC-Instagram-AI/appcast.xml",
            "SUPublicEDKey": Data(repeating: 42, count: 32).base64EncodedString(),
            "SURequireSignedFeed": true,
            "SUVerifyUpdateBeforeExtraction": true,
            "SUSignedFeedFailureExpirationInterval": 0,
            "SUAllowsAutomaticUpdates": false,
            "SUEnableAutomaticChecks": false
        ]
    }
}
