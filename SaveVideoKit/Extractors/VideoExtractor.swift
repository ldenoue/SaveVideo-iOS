import Foundation

public protocol VideoExtractor: Sendable {
    var platform: VideoPlatform { get }
    func extract(id: String, sourceURL: URL) async throws -> VideoMetadata
}

public actor VideoExtractionService {
    public static let shared = VideoExtractionService()

    private let session: URLSession
    private let xExtractor: XExtractor
    private let youTubeExtractor: YouTubeExtractor

    public init(session: URLSession? = nil) {
        let resolvedSession = session ?? Self.makeDefaultSession()
        self.session = resolvedSession
        self.xExtractor = XExtractor(session: resolvedSession)
        self.youTubeExtractor = YouTubeExtractor(session: resolvedSession)
    }

    public static func makeDefaultSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = [
            "Accept-Language": "en-US,en;q=0.9"
        ]
        return URLSession(configuration: config)
    }

    public func extract(
        from rawURL: URL,
        excludingYouTubeClients: Set<String> = []
    ) async throws -> VideoMetadata {
        let resolvedURL = try await expandIfShortener(rawURL)

        guard let parsed = URLParser.parse(resolvedURL) else {
            throw ExtractionError.unsupportedURL
        }

        switch parsed {
        case .xPost(let id, let canonicalURL):
            return try await xExtractor.extract(id: id, sourceURL: canonicalURL)
        case .youTubeVideo(let id, let canonicalURL):
            return try await youTubeExtractor.extract(
                id: id,
                sourceURL: canonicalURL,
                excludingClients: excludingYouTubeClients
            )
        }
    }

    private func expandIfShortener(_ url: URL) async throws -> URL {
        guard URLParser.isShortenerURL(url) else { return url }

        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )

        do {
            let (_, response) = try await session.data(for: request)
            if let finalURL = response.url, URLParser.parse(finalURL) != nil {
                return finalURL
            }
        } catch {
            // Fall through to GET redirect check.
        }

        var getRequest = URLRequest(url: url)
        getRequest.httpMethod = "GET"
        getRequest.setValue(request.value(forHTTPHeaderField: "User-Agent"), forHTTPHeaderField: "User-Agent")

        let (_, response) = try await session.data(for: getRequest)
        return response.url ?? url
    }
}
