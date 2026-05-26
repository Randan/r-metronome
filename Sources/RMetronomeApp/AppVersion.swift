import Foundation

enum AppVersion {
    static let fallbackMarketingVersion = "0.1.23"
    static let fallbackBuildNumber = "23"

    static var marketingVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? fallbackMarketingVersion
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? fallbackBuildNumber
    }

    @MainActor
    static var displayText: String {
        L.appVersion(marketingVersion, buildNumber)
    }
}
