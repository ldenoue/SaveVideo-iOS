import Foundation

public struct YouTubeExtractor: VideoExtractor, Sendable {
    public let platform: VideoPlatform = .youtube
    private let session: URLSession

    public enum ClientFieldValue: Sendable, Hashable {
        case string(String)
        case int(Int)

        var jsonValue: Any {
            switch self {
            case .string(let s): s
            case .int(let i): i
            }
        }
    }

    public struct InnerTubeClientProfile: Sendable {
        public let name: String
        public let clientID: String
        public let clientVersion: String
        public let userAgent: String
        public let sendReferer: Bool
        public let extraClientFields: [String: ClientFieldValue]

        /// Primary PO-token-free client returning direct progressive + adaptive H.264/AAC streams.
        public static let androidVR = InnerTubeClientProfile(
            name: "ANDROID_VR",
            clientID: "28",
            clientVersion: "1.62.27",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.62.27 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            sendReferer: false,
            extraClientFields: [
                "deviceMake": .string("Oculus"),
                "deviceModel": .string("Quest 3"),
                "androidSdkVersion": .int(32),
                "osName": .string("Android"),
                "osVersion": .string("12L")
            ]
        )

        public static let ios = InnerTubeClientProfile(
            name: "IOS",
            clientID: "5",
            clientVersion: "20.10.38",
            userAgent: "com.google.ios.youtube/20.10.38 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            sendReferer: false,
            extraClientFields: [
                "deviceMake": .string("Apple"),
                "deviceModel": .string("iPhone16,2"),
                "osName": .string("iPhone"),
                "osVersion": .string("18.3.2.22D82")
            ]
        )

        public static let android = InnerTubeClientProfile(
            name: "ANDROID",
            clientID: "3",
            clientVersion: "20.10.38",
            userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
            sendReferer: false,
            extraClientFields: [
                "androidSdkVersion": .int(34),
                "osName": .string("Android"),
                "osVersion": .string("14")
            ]
        )

        public static let webEmbedded = InnerTubeClientProfile(
            name: "WEB_EMBEDDED_PLAYER",
            clientID: "56",
            clientVersion: "1.20250301.01.00",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1",
            sendReferer: true,
            extraClientFields: [:]
        )

        public static let defaultChain: [InnerTubeClientProfile] = [.androidVR, .ios, .android, .webEmbedded]
    }

    public init(session: URLSession = VideoExtractionService.makeDefaultSession()) {
        self.session = session
    }

    public func extract(id: String, sourceURL: URL) async throws -> VideoMetadata {
        try await extract(id: id, sourceURL: sourceURL, excludingClients: [])
    }

    public func extract(
        id: String,
        sourceURL: URL,
        excludingClients: Set<String>
    ) async throws -> VideoMetadata {
        let profiles = InnerTubeClientProfile.defaultChain.filter { !excludingClients.contains($0.name) }
        var lastError: ExtractionError?
        var blocked403Error: ExtractionError?
        var progressiveFallback: VideoMetadata?

        for profile in profiles {
            do {
                let candidate = try await fetch(videoID: id, sourceURL: sourceURL, profile: profile)
                guard let filtered = await filterAccessibleVariants(in: candidate) else {
                    blocked403Error = .protectedOrUnavailable(
                        "The video host blocked direct download for this video (HTTP 403). Some videos require signing in on the site."
                    )
                    continue
                }
                let hasWorkingHD = filtered.items.first?.variants.contains(where: {
                    $0.kind == .adaptiveMuxed || ($0.kind == .progressive && ($0.height ?? 0) >= 720)
                }) ?? false
                if hasWorkingHD {
                    return filtered
                }
                if progressiveFallback == nil {
                    progressiveFallback = filtered
                }
            } catch let error as ExtractionError {
                lastError = error
            } catch {
                lastError = .networkFailure(error.localizedDescription)
            }
        }

        if let progressiveFallback {
            return progressiveFallback
        }
        throw blocked403Error ?? lastError ?? .noVideoFound(.youtube)
    }

    /// Probes one adaptive video+audio pair and one progressive URL (1-byte Range GET)
    /// to filter out HTTP 403 streams before showing quality options.
    private func filterAccessibleVariants(in metadata: VideoMetadata) async -> VideoMetadata? {
        guard let item = metadata.items.first else { return nil }
        let variants = item.variants

        let sampleProgressive = variants.first(where: { $0.kind == .progressive })
        let sampleAdaptive = variants.first(where: { $0.kind == .adaptiveMuxed })
        let sampleAudio = variants.first(where: { $0.kind == .audioOnly })

        async let progOK: Bool = {
            guard let v = sampleProgressive else { return false }
            return await self.probeAccessible(url: v.videoURL, userAgent: v.userAgent, referer: v.referer)
        }()

        async let adapVideoOK: Bool = {
            guard let v = sampleAdaptive else { return false }
            return await self.probeAccessible(url: v.videoURL, userAgent: v.userAgent, referer: v.referer)
        }()

        async let audioOK: Bool = {
            if let audioURL = sampleAdaptive?.audioURL ?? sampleAudio?.videoURL {
                let ua = sampleAdaptive?.userAgent ?? sampleAudio?.userAgent
                let ref = sampleAdaptive?.referer ?? sampleAudio?.referer
                return await self.probeAccessible(url: audioURL, userAgent: ua, referer: ref)
            }
            return false
        }()

        let (pOK, avOK, auOK) = await (progOK, adapVideoOK, audioOK)
        let adaptivePairOK = avOK && auOK

        let kept = variants.filter { variant in
            switch variant.kind {
            case .progressive: return pOK
            case .adaptiveMuxed: return adaptivePairOK
            case .audioOnly: return auOK
            }
        }

        guard !kept.isEmpty else { return nil }

        let updatedItem = VideoMediaItem(
            id: item.id,
            index: item.index,
            thumbnailURL: item.thumbnailURL,
            duration: item.duration,
            width: kept.first?.width ?? item.width,
            height: kept.first?.height ?? item.height,
            isGIF: item.isGIF,
            variants: kept
        )

        return VideoMetadata(
            id: metadata.id,
            platform: metadata.platform,
            sourceURL: metadata.sourceURL,
            title: metadata.title,
            authorName: metadata.authorName,
            authorHandle: metadata.authorHandle,
            thumbnailURL: metadata.thumbnailURL,
            duration: metadata.duration,
            items: [updatedItem],
            extractionSource: metadata.extractionSource,
            fetchedAt: metadata.fetchedAt
        )
    }

    /// Probes full-stream GET response headers (cancelling immediately before reading the body)
    /// because some servers allow tiny 1-byte Range requests even when full downloads return HTTP 403.
    private func probeAccessible(url: URL, userAgent: String?, referer: URL?) async -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        if let userAgent {
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        if let referer {
            request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            bytes.task.cancel()
            guard let http = response as? HTTPURLResponse else { return false }
            return (200..<300).contains(http.statusCode)
        } catch {
            return false
        }
    }

    private func fetch(
        videoID: String,
        sourceURL: URL,
        profile: InnerTubeClientProfile
    ) async throws -> VideoMetadata {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            throw ExtractionError.unsupportedURL
        }

        var clientDict: [String: Any] = [
            "clientName": profile.name,
            "clientVersion": profile.clientVersion,
            "hl": "en",
            "gl": "US"
        ]
        for (k, v) in profile.extraClientFields {
            clientDict[k] = v.jsonValue
        }

        var body: [String: Any] = [
            "videoId": videoID,
            "context": [
                "client": clientDict
            ],
            "contentCheckOk": true,
            "racyCheckOk": true
        ]

        if profile.name == "WEB_EMBEDDED_PLAYER" {
            body["context"] = [
                "client": clientDict,
                "thirdParty": [
                    "embedUrl": "https://www.youtube.com/"
                ]
            ]
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(profile.clientID, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(profile.clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw ExtractionError.networkFailure("Video service returned HTTP \(code).")
        }

        return try Self.parsePlayerResponse(
            data,
            videoID: videoID,
            sourceURL: sourceURL,
            clientName: profile.name,
            userAgent: profile.userAgent,
            referer: profile.sendReferer ? URL(string: "https://www.youtube.com/") : nil
        )
    }

    // MARK: - Parser (tested directly)

    public static func parsePlayerResponse(
        _ data: Data,
        videoID: String,
        sourceURL: URL,
        clientName: String,
        userAgent: String? = nil,
        referer: URL? = nil
    ) throws -> VideoMetadata {
        let decoder = JSONDecoder()
        let payload = try decoder.decode(YTPlayerResponse.self, from: data)

        if let playability = payload.playabilityStatus,
           let status = playability.status,
           status.uppercased() != "OK" {
            let reason = playability.reason ?? "This video cannot be played or downloaded right now."
            if status.uppercased() == "LOGIN_REQUIRED" {
                throw ExtractionError.protectedOrUnavailable(
                    "This video requires sign-in or verification (\(reason))."
                )
            }
            if status.uppercased() == "UNPLAYABLE" || status.uppercased() == "ERROR" {
                throw ExtractionError.protectedOrUnavailable(reason)
            }
            throw ExtractionError.protectedOrUnavailable(reason)
        }

        let details = payload.videoDetails
        let duration = details?.lengthSeconds.flatMap(Double.init)

        let progressiveRaw = payload.streamingData?.formats ?? []
        let adaptiveRaw = payload.streamingData?.adaptiveFormats ?? []

        var progressiveVariants: [VideoVariant] = []
        var cipheredCount = 0

        for fmt in progressiveRaw {
            guard let mime = fmt.mimeType?.lowercased(), mime.hasPrefix("video/mp4") else {
                continue
            }
            guard let urlString = fmt.url, let url = URL(string: urlString) else {
                if fmt.signatureCipher != nil || fmt.cipher != nil {
                    cipheredCount += 1
                }
                continue
            }
            let length = fmt.contentLength.flatMap(Int64.init)
            let height = fmt.height
            let fps = fmt.fps
            let label = Self.formatVideoLabel(
                height: height,
                fps: fps,
                qualityLabel: fmt.qualityLabel,
                requiresMuxing: false
            )
            progressiveVariants.append(VideoVariant(
                id: "prog-\(fmt.itag ?? 0)-\(height ?? 0)",
                label: label,
                width: fmt.width,
                height: height,
                bitrate: fmt.bitrate,
                fps: fps,
                container: "mp4",
                mimeType: mime,
                kind: .progressive,
                videoURL: url,
                contentLength: length,
                userAgent: userAgent,
                referer: referer,
                clientTag: clientName
            ))
        }

        // Best M4A/AAC audio stream for on-device muxing with adaptive H.264 MP4 video streams
        let audioCandidates = adaptiveRaw.compactMap { fmt -> (format: YTFormat, url: URL, length: Int64?)? in
            guard let mime = fmt.mimeType?.lowercased(),
                  mime.hasPrefix("audio/mp4"),
                  let urlString = fmt.url,
                  let url = URL(string: urlString) else {
                return nil
            }
            return (fmt, url, fmt.contentLength.flatMap(Int64.init))
        }

        // Prefer the original/default non-dubbed audio track on multi-language videos.
        let defaultAudioCandidates = audioCandidates.filter { $0.format.audioTrack?.audioIsDefault == true }
        let nonDubbedAudioCandidates = audioCandidates.filter { $0.format.audioTrack?.isAutoDubbed != true }
        let preferredAudioPool = !defaultAudioCandidates.isEmpty
            ? defaultAudioCandidates
            : (!nonDubbedAudioCandidates.isEmpty ? nonDubbedAudioCandidates : audioCandidates)

        let bestAudio = preferredAudioPool.max {
            ($0.format.averageBitrate ?? $0.format.bitrate ?? 0) < ($1.format.averageBitrate ?? $1.format.bitrate ?? 0)
        }

        var adaptiveVariants: [VideoVariant] = []
        if let bestAudio {
            // Only keep H.264 (avc1) video/mp4 streams so AVAssetExportSession passthrough works natively on iOS!
            let existingProgressiveHeights = Set(progressiveVariants.compactMap(\.height))

            for fmt in adaptiveRaw {
                guard let mime = fmt.mimeType?.lowercased(),
                      mime.hasPrefix("video/mp4"),
                      mime.contains("avc1") else {
                    continue
                }
                guard let urlString = fmt.url, let url = URL(string: urlString) else {
                    if fmt.signatureCipher != nil || fmt.cipher != nil {
                        cipheredCount += 1
                    }
                    continue
                }
                let height = fmt.height ?? 0
                // Skip adaptive variant if progressive MP4 already covers this height (prefer direct progressive)
                if height > 0 && existingProgressiveHeights.contains(height) {
                    continue
                }
                let videoLen = fmt.contentLength.flatMap(Int64.init)
                let combinedLen: Int64? = if let v = videoLen, let a = bestAudio.length {
                    v + a
                } else {
                    videoLen
                }
                let label = Self.formatVideoLabel(
                    height: fmt.height,
                    fps: fmt.fps,
                    qualityLabel: fmt.qualityLabel,
                    requiresMuxing: true
                )
                adaptiveVariants.append(VideoVariant(
                    id: "mux-\(fmt.itag ?? 0)-\(height)-\(fmt.fps ?? 30)",
                    label: label,
                    width: fmt.width,
                    height: fmt.height,
                    bitrate: fmt.bitrate,
                    fps: fmt.fps,
                    container: "mp4",
                    mimeType: mime,
                    kind: .adaptiveMuxed,
                    videoURL: url,
                    audioURL: bestAudio.url,
                    contentLength: combinedLen,
                    userAgent: userAgent,
                    referer: referer,
                    clientTag: clientName
                ))
            }
        }

        var audioVariants: [VideoVariant] = []
        if let bestAudio {
            let kbps = (bestAudio.format.averageBitrate ?? bestAudio.format.bitrate ?? 128000) / 1000
            audioVariants.append(VideoVariant(
                id: "audio-\(bestAudio.format.itag ?? 140)",
                label: "Audio Only (\(kbps) kbps M4A)",
                width: nil,
                height: nil,
                bitrate: bestAudio.format.averageBitrate ?? bestAudio.format.bitrate,
                fps: nil,
                container: "m4a",
                mimeType: "audio/mp4",
                kind: .audioOnly,
                videoURL: bestAudio.url,
                contentLength: bestAudio.length,
                userAgent: userAgent,
                referer: referer,
                clientTag: clientName
            ))
        }

        let dedupedVideos = Self.deduplicateAndSort(progressiveVariants + adaptiveVariants)
        let allVariants = dedupedVideos + audioVariants

        guard !allVariants.isEmpty else {
            if cipheredCount > 0 {
                throw ExtractionError.encryptedYouTubeStream(
                    "This video uses protected streams that cannot be saved directly on-device."
                )
            }
            throw ExtractionError.noVideoFound(.youtube)
        }

        let bestThumbnail = details?.thumbnail?.thumbnails?
            .sorted { ($0.width ?? 0) > ($1.width ?? 0) }
            .first?.url
            .flatMap(URL.init(string:))
            ?? URL(string: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg")

        let item = VideoMediaItem(
            id: videoID,
            index: 0,
            thumbnailURL: bestThumbnail,
            duration: duration,
            width: dedupedVideos.first?.width,
            height: dedupedVideos.first?.height,
            isGIF: false,
            variants: allVariants
        )

        return VideoMetadata(
            id: videoID,
            platform: .youtube,
            sourceURL: sourceURL,
            title: details?.title ?? "Video",
            authorName: details?.author,
            authorHandle: nil,
            thumbnailURL: bestThumbnail,
            duration: duration,
            items: [item],
            extractionSource: "YouTube InnerTube (\(clientName))"
        )
    }

    private static func formatVideoLabel(
        height: Int?,
        fps: Int?,
        qualityLabel: String?,
        requiresMuxing: Bool
    ) -> String {
        let base: String
        if let q = qualityLabel, !q.isEmpty {
            base = "\(q) MP4"
        } else if let h = height, h > 0 {
            if let fps, fps >= 50 {
                base = "\(h)p\(fps) MP4"
            } else {
                base = "\(h)p MP4"
            }
        } else {
            base = "MP4"
        }
        return requiresMuxing ? "\(base) • HD Mux" : base
    }

    private static func deduplicateAndSort(_ variants: [VideoVariant]) -> [VideoVariant] {
        var bestByKey: [String: VideoVariant] = [:]
        for variant in variants {
            let key = "\(variant.height ?? 0)-\(variant.fps ?? 30)"
            if let existing = bestByKey[key] {
                // Prefer progressive over adaptive at same height/fps; otherwise higher bitrate
                if existing.kind == .adaptiveMuxed && variant.kind == .progressive {
                    bestByKey[key] = variant
                } else if existing.kind == variant.kind && (variant.bitrate ?? 0) > (existing.bitrate ?? 0) {
                    bestByKey[key] = variant
                }
            } else {
                bestByKey[key] = variant
            }
        }

        return bestByKey.values.sorted {
            if $0.resolutionScore != $1.resolutionScore {
                return $0.resolutionScore > $1.resolutionScore
            }
            if $0.kind != $1.kind {
                return $0.kind == .progressive
            }
            return ($0.bitrate ?? 0) > ($1.bitrate ?? 0)
        }
    }
}

// MARK: - InnerTube JSON Models

private struct YTPlayerResponse: Decodable {
    let playabilityStatus: YTPlayabilityStatus?
    let videoDetails: YTVideoDetails?
    let streamingData: YTStreamingData?
}

private struct YTPlayabilityStatus: Decodable {
    let status: String?
    let reason: String?
}

private struct YTVideoDetails: Decodable {
    let videoId: String?
    let title: String?
    let author: String?
    let lengthSeconds: String?
    let thumbnail: YTThumbnailContainer?
}

private struct YTThumbnailContainer: Decodable {
    let thumbnails: [YTThumbnail]?
}

private struct YTThumbnail: Decodable {
    let url: String?
    let width: Int?
    let height: Int?
}

private struct YTStreamingData: Decodable {
    let formats: [YTFormat]?
    let adaptiveFormats: [YTFormat]?
}

private struct YTFormat: Decodable {
    let itag: Int?
    let url: String?
    let mimeType: String?
    let bitrate: Int?
    let averageBitrate: Int?
    let width: Int?
    let height: Int?
    let fps: Int?
    let qualityLabel: String?
    let contentLength: String?
    let signatureCipher: String?
    let cipher: String?
    let audioTrack: YTAudioTrack?
}

private struct YTAudioTrack: Decodable {
    let displayName: String?
    let id: String?
    let audioIsDefault: Bool?
    let isAutoDubbed: Bool?
}
