import Foundation

/// Donation links are optional and independent of all alarm scheduling or entitlement state.
/// Only HTTPS destinations explicitly configured by the project maintainer are accepted.
public enum SupportConfiguration {
    public static let amounts = [30, 60, 150, 300]

    public static func donationURL(_ configured: String?) -> URL? {
        guard let configured, !configured.isEmpty,
              configured == configured.trimmingCharacters(in: .whitespacesAndNewlines),
              let components = URLComponents(string: configured),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else { return nil }
        return url
    }

    public static func destination(for amount: Int, links: [String: String]) -> URL? {
        guard amounts.contains(amount) else { return nil }
        return donationURL(links[String(amount)])
    }
}
