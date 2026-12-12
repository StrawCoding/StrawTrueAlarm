import Foundation

public enum OnlineSoundSource {
    public static func httpsURL(_ value: String) -> URL? {
        guard let c = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.fragment == nil else { return nil }
        return c.url
    }

    public static func videoID(_ value: String) -> String? {
        guard let url = httpsURL(value), let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = c.host?.lowercased() else { return nil }
        let parts = c.path.split(separator: "/")
        let id: String?
        switch host {
        case "youtu.be": id = parts.count == 1 ? String(parts[0]) : nil
        case "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com":
            if c.path == "/watch" { id = c.queryItems?.first(where: { $0.name == "v" })?.value }
            else if parts.count == 2 && ["shorts", "live", "embed"].contains(String(parts[0])) { id = String(parts[1]) }
            else { id = nil }
        default: id = nil
        }
        guard let id, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
        return id
    }

    public static func isYouTubeHost(_ url: URL) -> Bool {
        guard let h = url.host?.lowercased() else { return false }
        return h == "youtu.be" || h == "youtube.com" || h.hasSuffix(".youtube.com")
    }
}
