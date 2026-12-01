import XCTest
@testable import Core
@testable import DesignSystem

final class DonateAnimationAndFundingTests: XCTestCase {
    func testWalletsRemainImmutableAndValidatable() {
        XCTAssertFalse(DonationConfig.wallets.isEmpty)
        XCTAssertEqual(DonationConfig.wallets.count, 4)
        for wallet in DonationConfig.wallets {
            XCTAssertTrue(DonationConfig.validate(wallet))
            XCTAssertFalse(wallet.address.isEmpty)
        }
    }

    func testDonateButtonDefaultTitleIsCompactCopy() {
        let button = DonateButton {}
        XCTAssertEqual(button.title, "Donate pls 🥺")
    }

    func testFundingPageURLRemainsConfiguredButIsNotRequiredForDonateAction() {
        // URL may exist for FUNDING.yml, but Donate UI must open the in-app sheet only.
        XCTAssertEqual(DonationConfig.fundingPageURL.scheme, "https")
        XCTAssertTrue(DonationConfig.hasConfiguredFundingPage)
    }
}
