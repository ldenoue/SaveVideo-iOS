import Foundation

public enum URLParser {
    private static let xHosts: Set<String> = [
        "x.com",
        "www.x.com",
        "mobile.x.com",
        "twitter.com",
        "www.twitter.com",
        "mobile.twitter.com",
        "fxtwitter.com",
        "www.fxtwitter.com",
        "vxtwitter.com",
        "www.vxtwitter.com",
        "fixupx.com",
        "www.fixupx.com",
        "fixvx.com",
        "www.fixvx.com",
        "nitter.net"
    ]

    private static let shortenerHosts: Set<String> = [
        "t.co",
        "www.t.co"
    ]

    /// Parses a direct X / Twitter post URL.
    public static func parse(_ url: URL) -> ParsedMediaURL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        guard let host = url.host?.lowercased() else { return nil }

        if xHosts.contains(host) {
            return parseXURL(url)
        }
        return nil
    }

    public static func isShortenerURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return shortenerHosts.contains(host)
    }

    /// Extracts the first supported X / Twitter or `t.co` URL from arbitrary shared text.
    public static func extractFirstSupportedURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let direct = URL(string: trimmed), parse(direct) != nil || isShortenerURL(direct) {
            return direct
        }

        let candidates = extractAllURLs(from: trimmed)
        if let supported = candidates.first(where: { parse($0) != nil }) {
            return supported
        }
        return candidates.first(where: { isShortenerURL($0) })
    }

    public static func extractAllURLs(from text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.matches(in: text, options: [], range: range).compactMap(\.url)
    }

    private static func parseXURL(_ url: URL) -> ParsedMediaURL? {
        let segments = url.pathComponents.filter { $0 != "/" }

        // Matches /<user>/status/<id>, /i/web/status/<id>, /i/status/<id>, /<user>/statuses/<id>
        if let statusIdx = segments.firstIndex(where: { $0.lowercased() == "status" || $0.lowercased() == "statuses" }),
           statusIdx + 1 < segments.count {
            let candidate = segments[statusIdx + 1]
            let digits = candidate.prefix(while: { $0.isNumber })
            if digits.count >= 5 {
                let id = String(digits)
                let canonical = URL(string: "https://x.com/i/status/\(id)")!
                return .xPost(id: id, canonicalURL: canonical)
            }
        }

        return nil
    }
}
