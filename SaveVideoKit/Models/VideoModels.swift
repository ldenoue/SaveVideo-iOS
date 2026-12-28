import Foundation

public enum VideoPlatform: String, Codable, CaseIterable, Sendable {
    case x
    case youtube

    public var displayName: String {
        switch self {
        case .x: "X / Twitter"
        case .youtube: "YouTube"
        }
    }

    public var shortName: String {
        switch self {
        case .x: "X"
        case .youtube: "YouTube"
        }
    }

    public var systemImage: String {
        switch self {
        case .x: "bubble.left.and.text.bubble.right.fill"
        case .youtube: "play.rectangle.fill"
        }
    }
}

public enum ParsedMediaURL: Equatable, Sendable {
    case xPost(id: String, canonicalURL: URL)
    case youTubeVideo(id: String, canonicalURL: URL)

    public var platform: VideoPlatform {
        switch self {
        case .xPost: .x
        case .youTubeVideo: .youtube
        }
    }

    public var identifier: String {
        switch self {
        case .xPost(let id, _), .youTubeVideo(let id, _): id
        }
    }

    public var canonicalURL: URL {
        switch self {
        case .xPost(_, let url), .youTubeVideo(_, let url): url
        }
    }
}

public enum VariantKind: String, Codable, Sendable {
    /// Video + audio combined in one MP4 container (can download directly anywhere).
    case progressive
    /// Separate video MP4 + audio M4A streams muxed on-device via AVFoundation.
    case adaptiveMuxed
    /// Audio-only stream (M4A/AAC).
    case audioOnly
}

public struct VideoVariant: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let width: Int?
    public let height: Int?
    public let bitrate: Int?
    public let fps: Int?
    public let container: String
    public let mimeType: String
    public let kind: VariantKind
    public let videoURL: URL
    public let audioURL: URL?
    public let contentLength: Int64?
    public let userAgent: String?
    public let referer: URL?
    public let clientTag: String?

    public init(
        id: String,
        label: String,
        width: Int? = nil,
        height: Int? = nil,
        bitrate: Int? = nil,
        fps: Int? = nil,
        container: String = "mp4",
        mimeType: String = "video/mp4",
        kind: VariantKind = .progressive,
        videoURL: URL,
        audioURL: URL? = nil,
        contentLength: Int64? = nil,
        userAgent: String? = nil,
        referer: URL? = nil,
        clientTag: String? = nil
    ) {
        self.id = id
        self.label = label
        self.width = width
        self.height = height
        self.bitrate = bitrate
        self.fps = fps
        self.container = container
        self.mimeType = mimeType
        self.kind = kind
        self.videoURL = videoURL
        self.audioURL = audioURL
        self.contentLength = contentLength
        self.userAgent = userAgent
        self.referer = referer
        self.clientTag = clientTag
    }

    public var resolutionScore: Int {
        if let h = height, let w = width {
            return max(w, h) * 10000 + min(w, h)
        }
        return (height ?? 0) * 10000
    }

    public var resolutionText: String {
        if let h = height, h > 0 {
            if let fps, fps >= 50 {
                return "\(h)p\(fps)"
            }
            return "\(h)p"
        }
        if kind == .audioOnly {
            return "Audio"
        }
        return "Video"
    }

    public var formattedSize: String? {
        guard let contentLength, contentLength > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: contentLength, countStyle: .file)
    }

    public var requiresMuxing: Bool {
        kind == .adaptiveMuxed && audioURL != nil
    }

    public var fileExtension: String {
        kind == .audioOnly ? (container.isEmpty ? "m4a" : container) : "mp4"
    }
}

public struct VideoMediaItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let index: Int
    public let thumbnailURL: URL?
    public let duration: TimeInterval?
    public let width: Int?
    public let height: Int?
    public let isGIF: Bool
    public let variants: [VideoVariant]

    public init(
        id: String,
        index: Int,
        thumbnailURL: URL? = nil,
        duration: TimeInterval? = nil,
        width: Int? = nil,
        height: Int? = nil,
        isGIF: Bool = false,
        variants: [VideoVariant]
    ) {
        self.id = id
        self.index = index
        self.thumbnailURL = thumbnailURL
        self.duration = duration
        self.width = width
        self.height = height
        self.isGIF = isGIF
        self.variants = variants
    }

    public var bestProgressiveVariant: VideoVariant? {
        variants.first(where: { $0.kind == .progressive })
    }

    public var bestVariant: VideoVariant? {
        variants.first(where: { $0.kind != .audioOnly }) ?? variants.first
    }
}

public struct VideoMetadata: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let platform: VideoPlatform
    public let sourceURL: URL
    public let title: String
    public let authorName: String?
    public let authorHandle: String?
    public let thumbnailURL: URL?
    public let duration: TimeInterval?
    public let items: [VideoMediaItem]
    public let extractionSource: String
    public let fetchedAt: Date

    public init(
        id: String,
        platform: VideoPlatform,
        sourceURL: URL,
        title: String,
        authorName: String? = nil,
        authorHandle: String? = nil,
        thumbnailURL: URL? = nil,
        duration: TimeInterval? = nil,
        items: [VideoMediaItem],
        extractionSource: String,
        fetchedAt: Date = Date()
    ) {
        self.id = id
        self.platform = platform
        self.sourceURL = sourceURL
        self.title = title
        self.authorName = authorName
        self.authorHandle = authorHandle
        self.thumbnailURL = thumbnailURL
        self.duration = duration
        self.items = items
        self.extractionSource = extractionSource
        self.fetchedAt = fetchedAt
    }

    public var formattedDuration: String? {
        guard let duration, duration > 0, duration.isFinite else { return nil }
        let totalSeconds = Int(duration.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public var displayAuthor: String? {
        if let name = authorName, !name.isEmpty, let handle = authorHandle, !handle.isEmpty {
            return "\(name) (@\(handle))"
        }
        if let handle = authorHandle, !handle.isEmpty {
            return "@\(handle)"
        }
        return authorName
    }
}

public enum SaveDestination: String, Codable, CaseIterable, Identifiable, Sendable {
    case photos
    case files
    case both

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .photos: "Photos"
        case .files: "Files"
        case .both: "Both"
        }
    }

    public var detail: String {
        switch self {
        case .photos: "Save to Camera Roll"
        case .files: "Save to App Library / Files"
        case .both: "Save to Photos & Files"
        }
    }

    public var systemImage: String {
        switch self {
        case .photos: "photo.on.rectangle.angled"
        case .files: "folder"
        case .both: "square.and.arrow.down.on.square"
        }
    }

    public var savesToPhotos: Bool {
        self == .photos || self == .both
    }

    public var savesToFiles: Bool {
        self == .files || self == .both
    }
}

public enum QualityPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case best
    case p1080
    case p720
    case dataSaver

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .best: "Best Available"
        case .p1080: "Up to 1080p"
        case .p720: "Up to 720p"
        case .dataSaver: "Data Saver (≤ 480p)"
        }
    }

    public var maxHeight: Int? {
        switch self {
        case .best: nil
        case .p1080: 1080
        case .p720: 720
        case .dataSaver: 480
        }
    }

    public func selectVariant(from variants: [VideoVariant], preferProgressive: Bool = false) -> VideoVariant? {
        let videoVariants = variants.filter { $0.kind != .audioOnly }
        guard !videoVariants.isEmpty else { return variants.first }

        let pool: [VideoVariant]
        if preferProgressive {
            let progressive = videoVariants.filter { $0.kind == .progressive }
            pool = progressive.isEmpty ? videoVariants : progressive
        } else {
            pool = videoVariants
        }

        if let maxHeight {
            let matching = pool.filter { ($0.height ?? 0) <= maxHeight && ($0.height ?? 0) > 0 }
            if let best = matching.max(by: { $0.resolutionScore < $1.resolutionScore }) {
                return best
            }
            return pool.min(by: { abs(($0.height ?? 720) - maxHeight) < abs(($1.height ?? 720) - maxHeight) })
        }

        return pool.max(by: {
            if $0.resolutionScore != $1.resolutionScore {
                return $0.resolutionScore < $1.resolutionScore
            }
            return ($0.bitrate ?? 0) < ($1.bitrate ?? 0)
        })
    }
}

public enum DownloadJobStatus: String, Codable, Sendable {
    case queued
    case downloading
    case muxing
    case saving
    case completed
    case failed
}

public struct DownloadJob: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let sourceURL: URL
    public let platform: VideoPlatform
    public let title: String
    public let author: String?
    public let thumbnailURL: URL?
    public let duration: TimeInterval?
    public let mediaItemIndex: Int
    public let selectedVariant: VideoVariant?
    public let destination: SaveDestination
    public let createdAt: Date
    public var status: DownloadJobStatus
    public var errorMessage: String?

    public init(
        id: UUID = UUID(),
        sourceURL: URL,
        platform: VideoPlatform,
        title: String,
        author: String? = nil,
        thumbnailURL: URL? = nil,
        duration: TimeInterval? = nil,
        mediaItemIndex: Int = 0,
        selectedVariant: VideoVariant? = nil,
        destination: SaveDestination,
        createdAt: Date = Date(),
        status: DownloadJobStatus = .queued,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.platform = platform
        self.title = title
        self.author = author
        self.thumbnailURL = thumbnailURL
        self.duration = duration
        self.mediaItemIndex = mediaItemIndex
        self.selectedVariant = selectedVariant
        self.destination = destination
        self.createdAt = createdAt
        self.status = status
        self.errorMessage = errorMessage
    }
}

public struct SavedVideoRecord: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let platform: VideoPlatform
    public let sourceURL: URL
    public let title: String
    public let author: String?
    public let thumbnailURL: URL?
    public let duration: TimeInterval?
    public let resolutionLabel: String
    public let fileSizeBytes: Int64
    public let destination: SaveDestination
    public let localFileName: String?
    public let localThumbnailName: String?
    public let photosLocalIdentifier: String?
    public let savedAt: Date

    public init(
        id: UUID = UUID(),
        platform: VideoPlatform,
        sourceURL: URL,
        title: String,
        author: String? = nil,
        thumbnailURL: URL? = nil,
        duration: TimeInterval? = nil,
        resolutionLabel: String,
        fileSizeBytes: Int64,
        destination: SaveDestination,
        localFileName: String? = nil,
        localThumbnailName: String? = nil,
        photosLocalIdentifier: String? = nil,
        savedAt: Date = Date()
    ) {
        self.id = id
        self.platform = platform
        self.sourceURL = sourceURL
        self.title = title
        self.author = author
        self.thumbnailURL = thumbnailURL
        self.duration = duration
        self.resolutionLabel = resolutionLabel
        self.fileSizeBytes = fileSizeBytes
        self.destination = destination
        self.localFileName = localFileName
        self.localThumbnailName = localThumbnailName
        self.photosLocalIdentifier = photosLocalIdentifier
        self.savedAt = savedAt
    }

    public var localFileURL: URL? {
        guard let localFileName else { return nil }
        let url = AppGroupConfig.downloadsDirectoryURL.appendingPathComponent(localFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var localThumbnailURL: URL? {
        guard let localThumbnailName else { return nil }
        let url = AppGroupConfig.thumbnailsDirectoryURL.appendingPathComponent(localThumbnailName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    public var formattedDuration: String? {
        guard let duration, duration > 0, duration.isFinite else { return nil }
        let total = Int(duration.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
