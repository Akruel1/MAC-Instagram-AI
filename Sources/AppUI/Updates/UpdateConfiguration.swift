import Foundation

struct UpdateConfiguration {
    static let productionFeed = "https://akruel1.github.io/MAC-Instagram-AI/appcast.xml"

    let feedURLString: String

    init?(infoDictionary: [String: Any]) {
        guard let feedURLString = infoDictionary["SUFeedURL"] as? String,
              feedURLString == Self.productionFeed,
              let publicKey = infoDictionary["SUPublicEDKey"] as? String,
              publicKey.utf8.count == 44,
              let decodedKey = Data(base64Encoded: publicKey),
              decodedKey.count == 32,
              decodedKey.base64EncodedString() == publicKey,
              infoDictionary["SURequireSignedFeed"] as? Bool == true,
              infoDictionary["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              infoDictionary["SUSignedFeedFailureExpirationInterval"] as? Int == 0,
              infoDictionary["SUAllowsAutomaticUpdates"] as? Bool == false,
              infoDictionary["SUEnableAutomaticChecks"] as? Bool == false else {
            return nil
        }

        self.feedURLString = feedURLString
    }
}
