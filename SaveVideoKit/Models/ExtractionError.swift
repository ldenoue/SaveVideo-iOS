import Foundation

public enum ExtractionError: LocalizedError, Sendable {
    case unsupportedURL
    case noURLFound
    case networkFailure(String)
    case invalidResponse(String)
    case noVideoFound(VideoPlatform)
    case protectedOrUnavailable(String)
    case encryptedYouTubeStream(String)
    case downloadFailed(String)
    case muxFailed(String)
    case photosPermissionDenied
    case photosSaveFailed(String)
    case fileSaveFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .unsupportedURL:
            "This link isn't a supported video URL."
        case .noURLFound:
            "No supported video link was found in the shared item."
        case .networkFailure(let detail):
            "Network error: \(detail)"
        case .invalidResponse(let detail):
            "Could not read video metadata: \(detail)"
        case .noVideoFound:
            "No downloadable video was found at this link."
        case .protectedOrUnavailable(let detail):
            detail
        case .encryptedYouTubeStream(let detail):
            detail
        case .downloadFailed(let detail):
            "Download failed: \(detail)"
        case .muxFailed(let detail):
            "Could not combine video and audio tracks: \(detail)"
        case .photosPermissionDenied:
            "Photos access was denied. Enable Add Photos permission in Settings to save to your Camera Roll."
        case .photosSaveFailed(let detail):
            "Could not save to Photos: \(detail)"
        case .fileSaveFailed(let detail):
            "Could not save file: \(detail)"
        case .cancelled:
            "Download cancelled."
        }
    }

    public var isRecoverableWithHandoff: Bool {
        switch self {
        case .muxFailed, .downloadFailed: true
        default: false
        }
    }

    public var isHTTP403: Bool {
        switch self {
        case .downloadFailed(let detail), .networkFailure(let detail):
            return detail.contains("403")
        default:
            return false
        }
    }
}
