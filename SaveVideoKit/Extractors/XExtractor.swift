import Foundation

public struct XExtractor: VideoExtractor, Sendable {
    public let platform: VideoPlatform = .x
    private let session: URLSession

    private static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    public init(session: URLSession = VideoExtractionService.makeDefaultSession()) {
        self.session = session
    }

    public func extract(id: String, sourceURL: URL) async throws -> VideoMetadata {
        var lastError: Error?

        // Primary: FxTwitter public API (rich metadata, multi-video, direct MP4 variants)
        do {
            return try await fetchFromFxTwitter(id: id, sourceURL: sourceURL)
        } catch let error as ExtractionError {
            // Don't swallow definitive "no video" unless syndication might disagree
            lastError = error
        } catch {
            lastError = error
        }

        // Fallback: Twitter Syndication endpoint (no auth, direct MP4 variants)
        do {
            return try await fetchFromSyndication(id: id, sourceURL: sourceURL)
        } catch {
            if let extractionError = lastError as? ExtractionError {
                throw extractionError
            }
            if let extractionError = error as? ExtractionError {
                throw extractionError
            }
            throw ExtractionError.networkFailure(error.localizedDescription)
        }
    }

    private func fetchFromFxTwitter(id: String, sourceURL: URL) async throws -> VideoMetadata {
        guard let apiURL = URL(string: "https://api.fxtwitter.com/status/\(id)") else {
            throw ExtractionError.unsupportedURL
        }

        var request = URLRequest(url: apiURL)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("SaveVideo-iOS/1.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ExtractionError.invalidResponse("No HTTP response from metadata service.")
        }

        if http.statusCode == 404 {
            throw ExtractionError.protectedOrUnavailable("This post was not found or may be private/deleted.")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ExtractionError.protectedOrUnavailable("This post is protected and cannot be accessed without signing in.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ExtractionError.networkFailure("Metadata service returned HTTP \(http.statusCode).")
        }

        return try Self.parseFxTwitterResponse(data, sourceURL: sourceURL)
    }

    private func fetchFromSyndication(id: String, sourceURL: URL) async throws -> VideoMetadata {
        let token = Self.syndicationToken(for: id)
        var components = URLComponents(string: "https://cdn.syndication.twimg.com/tweet-result")!
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "lang", value: "en"),
            URLQueryItem(name: "token", value: token)
        ]

        guard let apiURL = components.url else {
            throw ExtractionError.unsupportedURL
        }

        var request = URLRequest(url: apiURL)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://platform.twitter.com/", forHTTPHeaderField: "Referer")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ExtractionError.networkFailure("Video metadata endpoint unavailable.")
        }

        return try Self.parseSyndicationResponse(data, sourceURL: sourceURL)
    }

    // MARK: - Token helper

    public static func syndicationToken(for tweetID: String) -> String {
        guard let numericID = Double(tweetID) else { return "0" }
        let value = (numericID / 1e15) * Double.pi
        let base36 = encodeBase36(value)
        return base36.filter { $0 != "." && $0 != "0" }
    }

    private static func encodeBase36(_ value: Double) -> String {
        let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        guard value.isFinite && value > 0 else { return "0" }

        let integerPart = Int64(value)
        var fraction = value - Double(integerPart)

        var intString = ""
        var n = integerPart
        if n == 0 {
            intString = "0"
        } else {
            while n > 0 {
                let rem = Int(n % 36)
                intString.append(digits[rem])
                n /= 36
            }
            intString = String(intString.reversed())
        }

        var fracString = ""
        for _ in 0..<10 {
            fraction *= 36
            let d = Int(fraction)
            fracString.append(digits[min(max(d, 0), 35)])
            fraction -= Double(d)
            if fraction == 0 { break }
        }

        return fracString.isEmpty ? intString : "\(intString).\(fracString)"
    }

    // MARK: - Parsers (tested directly)

    public static func parseFxTwitterResponse(_ data: Data, sourceURL: URL) throws -> VideoMetadata {
        let decoder = JSONDecoder()
        let envelope = try decoder.decode(FxTweetEnvelope.self, from: data)

        guard let tweet = envelope.tweet else {
            if let message = envelope.message, !message.isEmpty {
                throw ExtractionError.protectedOrUnavailable(message)
            }
            throw ExtractionError.invalidResponse("Missing post data in response.")
        }

        let targetTweet: FxTweet
        if let videos = tweet.media?.videos, !videos.isEmpty {
            targetTweet = tweet
        } else if let quoted = tweet.quote, let qVideos = quoted.media?.videos, !qVideos.isEmpty {
            targetTweet = quoted
        } else {
            throw ExtractionError.noVideoFound(.x)
        }

        let videos = targetTweet.media?.videos ?? []
        var items: [VideoMediaItem] = []

        for (index, video) in videos.enumerated() {
            var variants: [VideoVariant] = []
            let rawFormats = video.formats ?? []

            for fmt in rawFormats {
                guard let urlString = fmt.url,
                      let url = URL(string: urlString),
                      (fmt.container?.lowercased() == "mp4" || url.pathExtension.lowercased() == "mp4" || fmt.mimeType?.contains("mp4") == true) else {
                    continue
                }

                let dims = parseDimensionsFromURL(url)
                let width = fmt.width ?? dims?.width ?? video.width
                let height = fmt.height ?? dims?.height ?? video.height
                let label = makeVariantLabel(height: height, width: width, bitrate: fmt.bitrate, isGIF: video.type == "gif")

                variants.append(VideoVariant(
                    id: "\(url.absoluteString)|\(fmt.bitrate ?? 0)",
                    label: label,
                    width: width,
                    height: height,
                    bitrate: fmt.bitrate,
                    container: "mp4",
                    mimeType: "video/mp4",
                    kind: .progressive,
                    videoURL: url
                ))
            }

            // Fallback to top-level direct URL if `formats` array was empty
            if variants.isEmpty, let directString = video.url, let directURL = URL(string: directString) {
                let dims = parseDimensionsFromURL(directURL)
                let width = video.width ?? dims?.width
                let height = video.height ?? dims?.height
                variants.append(VideoVariant(
                    id: directURL.absoluteString,
                    label: makeVariantLabel(height: height, width: width, bitrate: nil, isGIF: video.type == "gif"),
                    width: width,
                    height: height,
                    container: "mp4",
                    mimeType: "video/mp4",
                    kind: .progressive,
                    videoURL: directURL
                ))
            }

            let sorted = sortAndDeduplicate(variants)
            guard !sorted.isEmpty else { continue }

            items.append(VideoMediaItem(
                id: video.id ?? "\(targetTweet.id ?? "tweet")-\(index)",
                index: index,
                thumbnailURL: video.thumbnailURL.flatMap(URL.init(string:)),
                duration: video.duration,
                width: video.width,
                height: video.height,
                isGIF: video.type == "gif",
                variants: sorted
            ))
        }

        guard !items.isEmpty else {
            throw ExtractionError.noVideoFound(.x)
        }

        let cleanTitle = Self.sanitizedTitle(from: targetTweet.text, fallback: "Video")
        let canonical = targetTweet.url.flatMap(URL.init(string:)) ?? sourceURL

        return VideoMetadata(
            id: targetTweet.id ?? sourceURL.lastPathComponent,
            platform: .x,
            sourceURL: canonical,
            title: cleanTitle,
            authorName: targetTweet.author?.name,
            authorHandle: targetTweet.author?.screenName,
            thumbnailURL: items.first?.thumbnailURL,
            duration: items.first?.duration,
            items: items,
            extractionSource: "FxTwitter API"
        )
    }

    public static func parseSyndicationResponse(_ data: Data, sourceURL: URL) throws -> VideoMetadata {
        let decoder = JSONDecoder()
        let tweet = try decoder.decode(SyndicationTweet.self, from: data)

        let mediaEntries = (tweet.mediaDetails ?? []).filter {
            let type = $0.type?.lowercased()
            return type == "video" || type == "animated_gif"
        }

        var items: [VideoMediaItem] = []

        for (index, entry) in mediaEntries.enumerated() {
            let rawVariants = entry.videoInfo?.variants ?? []
            var variants: [VideoVariant] = []

            for raw in rawVariants {
                guard raw.contentType?.lowercased() == "video/mp4",
                      let urlString = raw.url,
                      let url = URL(string: urlString) else {
                    continue
                }
                let dims = parseDimensionsFromURL(url)
                let label = makeVariantLabel(
                    height: dims?.height,
                    width: dims?.width,
                    bitrate: raw.bitrate,
                    isGIF: entry.type == "animated_gif"
                )
                variants.append(VideoVariant(
                    id: "\(url.absoluteString)|\(raw.bitrate ?? 0)",
                    label: label,
                    width: dims?.width,
                    height: dims?.height,
                    bitrate: raw.bitrate,
                    container: "mp4",
                    mimeType: "video/mp4",
                    kind: .progressive,
                    videoURL: url
                ))
            }

            let sorted = sortAndDeduplicate(variants)
            guard !sorted.isEmpty else { continue }

            let durationSeconds = entry.videoInfo?.durationMillis.map { Double($0) / 1000.0 }
            items.append(VideoMediaItem(
                id: entry.idStr ?? "\(tweet.idStr ?? "tweet")-\(index)",
                index: index,
                thumbnailURL: entry.mediaURLHTTPS.flatMap(URL.init(string:)),
                duration: durationSeconds,
                width: entry.originalInfo?.width,
                height: entry.originalInfo?.height,
                isGIF: entry.type == "animated_gif",
                variants: sorted
            ))
        }

        guard !items.isEmpty else {
            throw ExtractionError.noVideoFound(.x)
        }

        let cleanTitle = Self.sanitizedTitle(from: tweet.text, fallback: "Video")
        return VideoMetadata(
            id: tweet.idStr ?? sourceURL.lastPathComponent,
            platform: .x,
            sourceURL: sourceURL,
            title: cleanTitle,
            authorName: tweet.user?.name,
            authorHandle: tweet.user?.screenName,
            thumbnailURL: items.first?.thumbnailURL,
            duration: items.first?.duration,
            items: items,
            extractionSource: "X Syndication"
        )
    }

    // MARK: - Helpers

    private static func parseDimensionsFromURL(_ url: URL) -> (width: Int, height: Int)? {
        // Twitter video URLs commonly encode resolution like /vid/avc1/1280x720/ or /vid/720x1280/
        let path = url.path
        let pattern = #"/(\d{2,4})x(\d{2,4})/"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: path, range: NSRange(path.startIndex..<path.endIndex, in: path)),
              let wRange = Range(match.range(at: 1), in: path),
              let hRange = Range(match.range(at: 2), in: path),
              let w = Int(path[wRange]),
              let h = Int(path[hRange]) else {
            return nil
        }
        return (w, h)
    }

    private static func makeVariantLabel(height: Int?, width: Int?, bitrate: Int?, isGIF: Bool) -> String {
        if isGIF {
            if let h = height, let w = width {
                return "GIF (\(w)×\(h)) MP4"
            }
            return "GIF MP4"
        }
        if let h = height, let w = width, h > 0, w > 0 {
            let shortSide = min(w, h)
            return "\(shortSide)p MP4 (\(w)×\(h))"
        }
        if let h = height, h > 0 {
            return "\(h)p MP4"
        }
        if let bitrate, bitrate > 0 {
            return "MP4 (\(bitrate / 1000) kbps)"
        }
        return "MP4"
    }

    private static func sortAndDeduplicate(_ variants: [VideoVariant]) -> [VideoVariant] {
        var seen = Set<String>()
        var unique: [VideoVariant] = []
        let sorted = variants.sorted {
            if $0.resolutionScore != $1.resolutionScore {
                return $0.resolutionScore > $1.resolutionScore
            }
            return ($0.bitrate ?? 0) > ($1.bitrate ?? 0)
        }
        for variant in sorted {
            let key = variant.videoURL.absoluteString
            if seen.insert(key).inserted {
                unique.append(variant)
            }
        }
        return unique
    }

    private static func sanitizedTitle(from text: String?, fallback: String) -> String {
        guard let text else { return fallback }
        // Strip trailing t.co links that X automatically appends to media tweets
        let cleaned = text
            .replacingOccurrences(of: #"https://t\.co/[A-Za-z0-9]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            return fallback
        }
        if cleaned.count > 140 {
            return String(cleaned.prefix(137)) + "…"
        }
        return cleaned
    }
}

// MARK: - FxTwitter JSON Models

private struct FxTweetEnvelope: Decodable {
    let code: Int?
    let message: String?
    let tweet: FxTweet?
}

private final class FxTweet: Decodable {
    let id: String?
    let url: String?
    let text: String?
    let author: FxAuthor?
    let media: FxMedia?
    let quote: FxTweet?
}

private struct FxAuthor: Decodable {
    let name: String?
    let screenName: String?

    enum CodingKeys: String, CodingKey {
        case name
        case screenName = "screen_name"
    }
}

private struct FxMedia: Decodable {
    let videos: [FxVideo]?
}

private struct FxVideo: Decodable {
    let id: String?
    let url: String?
    let thumbnailURL: String?
    let duration: Double?
    let width: Int?
    let height: Int?
    let type: String?
    let formats: [FxVideoFormat]?

    enum CodingKeys: String, CodingKey {
        case id, url, duration, width, height, type, formats
        case thumbnailURL = "thumbnail_url"
    }
}

private struct FxVideoFormat: Decodable {
    let url: String?
    let bitrate: Int?
    let container: String?
    let codec: String?
    let mimeType: String?
    let width: Int?
    let height: Int?

    enum CodingKeys: String, CodingKey {
        case url, bitrate, container, codec, width, height
        case mimeType = "mime_type"
    }
}

// MARK: - Twitter Syndication JSON Models

private struct SyndicationTweet: Decodable {
    let idStr: String?
    let text: String?
    let user: SyndicationUser?
    let mediaDetails: [SyndicationMedia]?

    enum CodingKeys: String, CodingKey {
        case text, user, mediaDetails
        case idStr = "id_str"
    }
}

private struct SyndicationUser: Decodable {
    let name: String?
    let screenName: String?

    enum CodingKeys: String, CodingKey {
        case name
        case screenName = "screen_name"
    }
}

private struct SyndicationMedia: Decodable {
    let idStr: String?
    let type: String?
    let mediaURLHTTPS: String?
    let originalInfo: SyndicationOriginalInfo?
    let videoInfo: SyndicationVideoInfo?

    enum CodingKeys: String, CodingKey {
        case type, originalInfo, videoInfo
        case idStr = "id_str"
        case mediaURLHTTPS = "media_url_https"
    }
}

private struct SyndicationOriginalInfo: Decodable {
    let width: Int?
    let height: Int?
}

private struct SyndicationVideoInfo: Decodable {
    let durationMillis: Int?
    let variants: [SyndicationVariant]?

    enum CodingKeys: String, CodingKey {
        case variants
        case durationMillis = "duration_millis"
    }
}

private struct SyndicationVariant: Decodable {
    let bitrate: Int?
    let contentType: String?
    let url: String?

    enum CodingKeys: String, CodingKey {
        case bitrate, url
        case contentType = "content_type"
    }
}
