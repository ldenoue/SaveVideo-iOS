import AVFoundation
import Foundation
import Photos
import UIKit

public struct SaveResult: Sendable {
    public let record: SavedVideoRecord
    public let exportedFileURL: URL?
}

public struct DownloadedTempMedia: Equatable, Sendable {
    public let fileURL: URL
    public let tempDirectoryURL: URL
    public let record: SavedVideoRecord
    public let isAudioOnly: Bool

    public init(
        fileURL: URL,
        tempDirectoryURL: URL,
        record: SavedVideoRecord,
        isAudioOnly: Bool
    ) {
        self.fileURL = fileURL
        self.tempDirectoryURL = tempDirectoryURL
        self.record = record
        self.isAudioOnly = isAudioOnly
    }

    public func eraseFromDisk() {
        try? FileManager.default.removeItem(at: tempDirectoryURL)
    }
}

public enum SaveService {
    /// Downloads (and muxes if needed) and persists the finished media into the shared App Group library
    /// so it appears in the main SaveVideo app, while erasing temporary intermediate files immediately.
    public static func downloadAndSaveToLibrary(
        metadata: VideoMetadata,
        item: VideoMediaItem,
        variant: VideoVariant,
        downloader: VideoDownloader = .shared,
        store: SharedStore = .shared,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> DownloadedTempMedia {
        let tempMedia = try await downloadToTemporaryFile(
            metadata: metadata,
            item: item,
            variant: variant,
            downloader: downloader,
            store: store,
            onProgress: onProgress
        )

        defer {
            tempMedia.eraseFromDisk()
        }

        let ext = variant.fileExtension
        let cleanName = sanitizedFileName(
            title: metadata.title,
            platform: metadata.platform,
            ext: ext
        )
        let targetURL = uniqueFileURL(
            in: AppGroupConfig.downloadsDirectoryURL,
            baseName: cleanName,
            ext: ext
        )

        do {
            try moveOrCopyItem(from: tempMedia.fileURL, to: targetURL)
        } catch {
            throw ExtractionError.fileSaveFailed(error.localizedDescription)
        }

        var localThumbName = await cacheThumbnail(from: item.thumbnailURL ?? metadata.thumbnailURL)
        if localThumbName == nil && variant.kind != .audioOnly {
            localThumbName = await generateVideoThumbnail(for: targetURL)
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: targetURL.path)[.size] as? Int64)
            ?? tempMedia.record.fileSizeBytes

        let persistedRecord = SavedVideoRecord(
            platform: metadata.platform,
            sourceURL: metadata.sourceURL,
            title: metadata.title,
            author: metadata.displayAuthor,
            thumbnailURL: item.thumbnailURL ?? metadata.thumbnailURL,
            duration: item.duration ?? metadata.duration,
            resolutionLabel: variant.resolutionText,
            fileSizeBytes: fileSize,
            destination: .files,
            localFileName: targetURL.lastPathComponent,
            localThumbnailName: localThumbName,
            photosLocalIdentifier: nil
        )

        store.addHistoryRecord(persistedRecord)

        return DownloadedTempMedia(
            fileURL: targetURL,
            tempDirectoryURL: targetURL,
            record: persistedRecord,
            isAudioOnly: variant.kind == .audioOnly
        )
    }

    /// Downloads (and muxes if needed) into a temporary directory for immediate preview & sharing.
    /// Automatically retries with an alternate client profile if a stream returns HTTP 403.
    /// Call `DownloadedTempMedia.eraseFromDisk()` when the user dismisses the Saved screen.
    public static func downloadToTemporaryFile(
        metadata: VideoMetadata,
        item: VideoMediaItem,
        variant: VideoVariant,
        downloader: VideoDownloader = .shared,
        store: SharedStore = .shared,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> DownloadedTempMedia {
        do {
            return try await performTemporaryDownload(
                metadata: metadata,
                item: item,
                variant: variant,
                downloader: downloader,
                onProgress: onProgress
            )
        } catch let error as ExtractionError where error.isHTTP403 {
            // Re-extract fresh URLs (excluding the client that 403'd) and retry seamlessly once.
            var excluded: Set<String> = []
            if let tag = variant.clientTag {
                excluded.insert(tag)
            }
            let refreshedMetadata: VideoMetadata
            do {
                refreshedMetadata = try await VideoExtractionService.shared.extract(
                    from: metadata.sourceURL,
                    excludingYouTubeClients: excluded
                )
            } catch {
                // If all alternate clients failed, try once more with full chain (handles expired URLs).
                refreshedMetadata = try await VideoExtractionService.shared.extract(from: metadata.sourceURL)
            }

            let refreshedItem = refreshedMetadata.items[min(item.index, max(refreshedMetadata.items.count - 1, 0))]
            let matchedVariant = matchVariant(to: variant, in: refreshedItem.variants)
                ?? refreshedItem.bestVariant

            guard let retryVariant = matchedVariant else {
                throw error
            }

            return try await performTemporaryDownload(
                metadata: refreshedMetadata,
                item: refreshedItem,
                variant: retryVariant,
                downloader: downloader,
                onProgress: onProgress
            )
        }
    }

    private static func performTemporaryDownload(
        metadata: VideoMetadata,
        item: VideoMediaItem,
        variant: VideoVariant,
        downloader: VideoDownloader,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> DownloadedTempMedia {
        let tempDir = AppGroupConfig.temporaryDownloadsDirectoryURL
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        do {
            let cleanName = sanitizedFileName(
                title: metadata.title,
                platform: metadata.platform,
                ext: variant.fileExtension
            )
            let finalTempFile = tempDir.appendingPathComponent("\(cleanName).\(variant.fileExtension)")

            if variant.requiresMuxing, let audioURL = variant.audioURL {
                _ = try await downloadAndMuxConcurrently(
                    videoURL: variant.videoURL,
                    audioURL: audioURL,
                    estimatedTotalBytes: variant.contentLength,
                    tempDir: tempDir,
                    outputURL: finalTempFile,
                    userAgent: variant.userAgent,
                    referer: variant.referer,
                    downloader: downloader,
                    onProgress: onProgress
                )
            } else {
                _ = try await downloader.download(
                    from: variant.videoURL,
                    to: finalTempFile,
                    userAgent: variant.userAgent,
                    referer: variant.referer,
                    phase: .downloadingVideo,
                    onProgress: onProgress
                )
            }

            try Task.checkCancellation()

            let fileSize = (try? FileManager.default.attributesOfItem(atPath: finalTempFile.path)[.size] as? Int64) ?? 0

            let record = SavedVideoRecord(
                platform: metadata.platform,
                sourceURL: metadata.sourceURL,
                title: metadata.title,
                author: metadata.displayAuthor,
                thumbnailURL: item.thumbnailURL ?? metadata.thumbnailURL,
                duration: item.duration ?? metadata.duration,
                resolutionLabel: variant.resolutionText,
                fileSizeBytes: fileSize,
                destination: .photos,
                localFileName: nil,
                localThumbnailName: nil,
                photosLocalIdentifier: nil
            )

            return DownloadedTempMedia(
                fileURL: finalTempFile,
                tempDirectoryURL: tempDir,
                record: record,
                isAudioOnly: variant.kind == .audioOnly
            )
        } catch {
            try? FileManager.default.removeItem(at: tempDir)
            throw error
        }
    }

    private static func matchVariant(to original: VideoVariant, in candidates: [VideoVariant]) -> VideoVariant? {
        if original.kind == .audioOnly {
            return candidates.first(where: { $0.kind == .audioOnly })
        }
        let videoCandidates = candidates.filter { $0.kind != .audioOnly }
        guard !videoCandidates.isEmpty else { return candidates.first }
        if let targetHeight = original.height {
            if let exact = videoCandidates.first(where: { $0.height == targetHeight }) {
                return exact
            }
            return videoCandidates.min(by: {
                abs(($0.height ?? 0) - targetHeight) < abs(($1.height ?? 0) - targetHeight)
            })
        }
        return videoCandidates.first
    }

    public static func eraseAllTemporaryDownloads() {
        let dir = AppGroupConfig.temporaryDownloadsDirectoryURL
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
    }

    public static func downloadAndSave(
        metadata: VideoMetadata,
        item: VideoMediaItem,
        variant: VideoVariant,
        destination: SaveDestination,
        downloader: VideoDownloader = .shared,
        store: SharedStore = .shared,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> SaveResult {
        let tempDir = AppGroupConfig.temporaryDownloadsDirectoryURL
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let finalTempFile: URL
        if variant.requiresMuxing, let audioURL = variant.audioURL {
            let muxedTemp = tempDir.appendingPathComponent("muxed.mp4")
            finalTempFile = try await downloadAndMuxConcurrently(
                videoURL: variant.videoURL,
                audioURL: audioURL,
                estimatedTotalBytes: variant.contentLength,
                tempDir: tempDir,
                outputURL: muxedTemp,
                userAgent: variant.userAgent,
                referer: variant.referer,
                downloader: downloader,
                onProgress: onProgress
            )
        } else {
            let rawTemp = tempDir.appendingPathComponent("media.\(variant.fileExtension)")
            finalTempFile = try await downloader.download(
                from: variant.videoURL,
                to: rawTemp,
                userAgent: variant.userAgent,
                referer: variant.referer,
                phase: .downloadingVideo,
                onProgress: onProgress
            )
        }

        try Task.checkCancellation()

        onProgress(DownloadProgress(bytesWritten: 1, totalBytesExpected: 1, phase: .saving))

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: finalTempFile.path)[.size] as? Int64) ?? 0

        var photosLocalID: String?
        if destination.savesToPhotos && variant.kind != .audioOnly {
            photosLocalID = try await saveVideoToPhotos(fileURL: finalTempFile)
        }

        var localFileName: String?
        var exportedFileURL: URL?
        if destination.savesToFiles || variant.kind == .audioOnly {
            let sanitized = sanitizedFileName(title: metadata.title, platform: metadata.platform, ext: variant.fileExtension)
            let targetURL = uniqueFileURL(in: AppGroupConfig.downloadsDirectoryURL, baseName: sanitized, ext: variant.fileExtension)
            do {
                try FileManager.default.copyItem(at: finalTempFile, to: targetURL)
                localFileName = targetURL.lastPathComponent
                exportedFileURL = targetURL
            } catch {
                throw ExtractionError.fileSaveFailed(error.localizedDescription)
            }
        }

        let localThumbName = await cacheThumbnail(from: item.thumbnailURL ?? metadata.thumbnailURL)

        let record = SavedVideoRecord(
            platform: metadata.platform,
            sourceURL: metadata.sourceURL,
            title: metadata.title,
            author: metadata.displayAuthor,
            thumbnailURL: item.thumbnailURL ?? metadata.thumbnailURL,
            duration: item.duration ?? metadata.duration,
            resolutionLabel: variant.resolutionText,
            fileSizeBytes: fileSize,
            destination: variant.kind == .audioOnly ? .files : destination,
            localFileName: localFileName,
            localThumbnailName: localThumbName,
            photosLocalIdentifier: photosLocalID
        )

        store.addHistoryRecord(record)
        return SaveResult(record: record, exportedFileURL: exportedFileURL)
    }

    public static func saveExistingVideoToPhotos(fileURL: URL) async throws -> String {
        try await saveVideoToPhotos(fileURL: fileURL)
    }

    public static func photosAuthorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .addOnly)
    }

    private static func saveVideoToPhotos(fileURL: URL) async throws -> String {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ExtractionError.photosPermissionDenied
        }

        return try await withCheckedThrowingContinuation { continuation in
            let idBox = LockedBox<String?>(nil)
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
                idBox.set(request?.placeholderForCreatedAsset?.localIdentifier)
            }) { success, error in
                if let error {
                    continuation.resume(throwing: ExtractionError.photosSaveFailed(error.localizedDescription))
                } else if success {
                    continuation.resume(returning: idBox.get() ?? "")
                } else {
                    continuation.resume(throwing: ExtractionError.photosSaveFailed("Unknown Photos save error."))
                }
            }
        }
    }

    private static func cacheThumbnail(from remoteURL: URL?) async -> String? {
        guard let remoteURL else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: remoteURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), !data.isEmpty else {
                return nil
            }
            let fileName = "\(UUID().uuidString).jpg"
            let target = AppGroupConfig.thumbnailsDirectoryURL.appendingPathComponent(fileName)
            try data.write(to: target, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    public static func sanitizedFileName(title: String, platform: VideoPlatform, ext: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let cleanedScalars = title.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " }
        let collapsed = String(cleanedScalars)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = collapsed.isEmpty ? "Video" : String(collapsed.prefix(48))
        return base.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func downloadAndMuxConcurrently(
        videoURL: URL,
        audioURL: URL,
        estimatedTotalBytes: Int64?,
        tempDir: URL,
        outputURL: URL,
        userAgent: String?,
        referer: URL?,
        downloader: VideoDownloader,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        let videoTemp = tempDir.appendingPathComponent("raw_video.mp4")
        let audioTemp = tempDir.appendingPathComponent("raw_audio.m4a")
        let tracker = CombinedProgressTracker(estimatedTotalBytes: estimatedTotalBytes ?? 0)

        defer {
            try? FileManager.default.removeItem(at: videoTemp)
            try? FileManager.default.removeItem(at: audioTemp)
        }

        async let videoDownload = downloader.download(
            from: videoURL,
            to: videoTemp,
            userAgent: userAgent,
            referer: referer,
            phase: .downloadingVideoAndAudio
        ) { prog in
            onProgress(tracker.updateVideo(written: prog.bytesWritten, expected: prog.totalBytesExpected))
        }

        async let audioDownload = downloader.download(
            from: audioURL,
            to: audioTemp,
            userAgent: userAgent,
            referer: referer,
            phase: .downloadingVideoAndAudio
        ) { prog in
            onProgress(tracker.updateAudio(written: prog.bytesWritten, expected: prog.totalBytesExpected))
        }

        let (downloadedVideo, downloadedAudio) = try await (videoDownload, audioDownload)
        try Task.checkCancellation()

        onProgress(DownloadProgress(bytesWritten: 0, totalBytesExpected: 0, phase: .muxing))
        return try await MediaMuxer.mux(
            videoURL: downloadedVideo,
            audioURL: downloadedAudio,
            outputURL: outputURL
        )
    }

    private static func moveOrCopyItem(from sourceURL: URL, to destinationURL: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        do {
            try fm.moveItem(at: sourceURL, to: destinationURL)
        } catch {
            try fm.copyItem(at: sourceURL, to: destinationURL)
            try? fm.removeItem(at: sourceURL)
        }
    }

    private static func generateVideoThumbnail(for videoURL: URL) async -> String? {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        do {
            let (cgImage, _) = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600))
            let uiImage = UIImage(cgImage: cgImage)
            guard let jpegData = uiImage.jpegData(compressionQuality: 0.78) else { return nil }
            let fileName = "\(UUID().uuidString).jpg"
            let target = AppGroupConfig.thumbnailsDirectoryURL.appendingPathComponent(fileName)
            try jpegData.write(to: target, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    private static func uniqueFileURL(in directory: URL, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent("\(baseName).\(ext)")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName) (\(counter)).\(ext)")
            counter += 1
        }
        return candidate
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Value) {
        lock.lock()
        value = newValue
        lock.unlock()
    }
}

private final class CombinedProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private let estimatedTotalBytes: Int64
    private var videoWritten: Int64 = 0
    private var videoExpected: Int64 = 0
    private var audioWritten: Int64 = 0
    private var audioExpected: Int64 = 0

    init(estimatedTotalBytes: Int64) {
        self.estimatedTotalBytes = max(estimatedTotalBytes, 0)
    }

    func updateVideo(written: Int64, expected: Int64) -> DownloadProgress {
        lock.lock()
        defer { lock.unlock() }
        videoWritten = max(videoWritten, written)
        if expected > 0 { videoExpected = expected }
        return snapshotLocked()
    }

    func updateAudio(written: Int64, expected: Int64) -> DownloadProgress {
        lock.lock()
        defer { lock.unlock() }
        audioWritten = max(audioWritten, written)
        if expected > 0 { audioExpected = expected }
        return snapshotLocked()
    }

    private func snapshotLocked() -> DownloadProgress {
        let totalWritten = videoWritten + audioWritten
        let reportedExpected: Int64
        if videoExpected > 0 && audioExpected > 0 {
            reportedExpected = videoExpected + audioExpected
        } else {
            reportedExpected = max(estimatedTotalBytes, videoExpected + audioExpected)
        }
        return DownloadProgress(
            bytesWritten: totalWritten,
            totalBytesExpected: reportedExpected,
            phase: .downloadingVideoAndAudio
        )
    }
}
