import AVFoundation
import Foundation

public enum MediaMuxer {
    /// Combines a video-only MP4 and an audio-only M4A file into a single MP4 on-device using AVFoundation.
    public static func mux(
        videoURL: URL,
        audioURL: URL,
        outputURL: URL
    ) async throws -> URL {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let composition = AVMutableComposition()

        guard let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first else {
            throw ExtractionError.muxFailed("Missing video track.")
        }
        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw ExtractionError.muxFailed("Could not allocate video composition track.")
        }

        let videoDuration = try await videoAsset.load(.duration)
        let videoRange = CMTimeRange(start: .zero, duration: videoDuration)
        try compVideoTrack.insertTimeRange(videoRange, of: videoTrack, at: .zero)
        compVideoTrack.preferredTransform = try await videoTrack.load(.preferredTransform)

        if let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first,
           let compAudioTrack = composition.addMutableTrack(
               withMediaType: .audio,
               preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            let audioDuration = try await audioAsset.load(.duration)
            let clampedDuration = CMTimeMinimum(videoDuration, audioDuration)
            try compAudioTrack.insertTimeRange(
                CMTimeRange(start: .zero, duration: clampedDuration),
                of: audioTrack,
                at: .zero
            )
        }

        let fm = FileManager.default
        try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: outputURL.path) {
            try fm.removeItem(at: outputURL)
        }

        // Try zero-reencode passthrough first (super fast, lossless, low memory).
        do {
            return try await export(composition: composition, to: outputURL, preset: AVAssetExportPresetPassthrough)
        } catch {
            if fm.fileExists(atPath: outputURL.path) {
                try? fm.removeItem(at: outputURL)
            }
            return try await export(composition: composition, to: outputURL, preset: AVAssetExportPresetHighestQuality)
        }
    }

    private static func export(
        composition: AVMutableComposition,
        to outputURL: URL,
        preset: String
    ) async throws -> URL {
        guard let exporter = AVAssetExportSession(asset: composition, presetName: preset) else {
            throw ExtractionError.muxFailed("Export session could not be created for preset \(preset).")
        }

        exporter.outputURL = outputURL
        exporter.outputFileType = exporter.supportedFileTypes.contains(.mp4) ? .mp4 : .mov
        exporter.shouldOptimizeForNetworkUse = true

        await exporter.export()

        switch exporter.status {
        case .completed:
            return outputURL
        case .cancelled:
            throw ExtractionError.cancelled
        case .failed:
            throw ExtractionError.muxFailed(exporter.error?.localizedDescription ?? "Export failed.")
        default:
            throw ExtractionError.muxFailed("Unexpected export status: \(exporter.status.rawValue)")
        }
    }
}
