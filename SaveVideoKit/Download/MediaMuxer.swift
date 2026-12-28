import AVFoundation
import Foundation

public enum MediaMuxer {
    /// Combines a video-only MP4 and an audio-only M4A file into a single MP4 on-device using AVFoundation.
    public static func mux(
        videoURL: URL,
        audioURL: URL,
        outputURL: URL
    ) async throws -> URL {
        // Normalize fragmented MP4 headers (mvhd/tkhd/mdhd durations must be 0 when mvex is present;
        // otherwise AVFoundation double-counts moov + moof durations and freezes the tail frame).
        normalizeFragmentedMP4HeaderIfNeeded(at: videoURL)
        normalizeFragmentedMP4HeaderIfNeeded(at: audioURL)

        let options = [AVURLAssetPreferPreciseDurationAndTimingKey: true]
        let videoAsset = AVURLAsset(url: videoURL, options: options)
        let audioAsset = AVURLAsset(url: audioURL, options: options)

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

    /// Reads only the leading `moov` box (a few KB) and zeros `mvhd`/`tkhd`/`mdhd` durations in-place
    /// when an `mvex` (fragmented MP4) box is present, matching ISO 14496-12.
    public static func normalizeFragmentedMP4HeaderIfNeeded(at fileURL: URL) {
        guard let handle = try? FileHandle(forUpdating: fileURL) else { return }
        defer { try? handle.close() }

        let maxScanBytes = 256 * 1024
        guard let headerData = try? handle.read(upToCount: maxScanBytes), headerData.count >= 16 else {
            return
        }

        var bytes = [UInt8](headerData)
        guard let moovRange = findBox(named: "moov", in: bytes, start: 0, end: bytes.count) else {
            return
        }
        // Only patch fragmented MP4s that contain an `mvex` box inside `moov`.
        guard findBox(named: "mvex", in: bytes, start: moovRange.contentStart, end: moovRange.end) != nil else {
            return
        }

        var modified = false
        zeroDurationsInContainer(&bytes, start: moovRange.contentStart, end: moovRange.end, modified: &modified)
        guard modified else { return }

        do {
            try handle.seek(toOffset: UInt64(moovRange.start))
            try handle.write(contentsOf: Data(bytes[moovRange.start..<moovRange.end]))
        } catch {
            // Non-fatal: fall back to original file untouched.
        }
    }

    private struct MP4BoxRange {
        let start: Int
        let contentStart: Int
        let end: Int
    }

    private static func readUInt32BE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private static func findBox(named target: String, in bytes: [UInt8], start: Int, end: Int) -> MP4BoxRange? {
        let targetBytes = Array(target.utf8)
        var pos = start
        while pos + 8 <= end {
            let size32 = Int(readUInt32BE(bytes, at: pos))
            guard size32 >= 8, pos + size32 <= end else { break }
            if bytes[pos + 4] == targetBytes[0],
               bytes[pos + 5] == targetBytes[1],
               bytes[pos + 6] == targetBytes[2],
               bytes[pos + 7] == targetBytes[3] {
                return MP4BoxRange(start: pos, contentStart: pos + 8, end: pos + size32)
            }
            pos += size32
        }
        return nil
    }

    private static func zeroDurationsInContainer(
        _ bytes: inout [UInt8],
        start: Int,
        end: Int,
        modified: inout Bool
    ) {
        var pos = start
        while pos + 8 <= end {
            let size = Int(readUInt32BE(bytes, at: pos))
            guard size >= 8, pos + size <= end else { break }
            let type = String(bytes: bytes[(pos + 4)..<(pos + 8)], encoding: .ascii) ?? ""

            switch type {
            case "mvhd", "mdhd":
                let versionOffset = pos + 8
                guard versionOffset < pos + size else { break }
                let version = bytes[versionOffset]
                let durOffset = version == 0 ? pos + 24 : pos + 32
                let durLen = version == 0 ? 4 : 8
                if durOffset + durLen <= pos + size {
                    for i in durOffset..<(durOffset + durLen) where bytes[i] != 0 {
                        bytes[i] = 0
                        modified = true
                    }
                }
            case "tkhd":
                let versionOffset = pos + 8
                guard versionOffset < pos + size else { break }
                let version = bytes[versionOffset]
                let durOffset = version == 0 ? pos + 28 : pos + 36
                let durLen = version == 0 ? 4 : 8
                if durOffset + durLen <= pos + size {
                    for i in durOffset..<(durOffset + durLen) where bytes[i] != 0 {
                        bytes[i] = 0
                        modified = true
                    }
                }
            case "trak", "mdia":
                zeroDurationsInContainer(&bytes, start: pos + 8, end: pos + size, modified: &modified)
            default:
                break
            }

            pos += size
        }
    }
}
