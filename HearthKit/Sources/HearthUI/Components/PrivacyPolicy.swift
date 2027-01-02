import Foundation

/// Where the app's privacy policy can be read, as the build was told (`HEARTH_PRIVACY_POLICY_URL`).
enum PrivacyPolicy {
    /// `nil` in a build that was given no address, which then offers none.
    static let url: URL? = (Bundle.main.object(forInfoDictionaryKey: "HearthPrivacyPolicyURL") as? String)
        .flatMap(URL.init(string:))
        .flatMap { $0.scheme == "https" ? $0 : nil }
}
