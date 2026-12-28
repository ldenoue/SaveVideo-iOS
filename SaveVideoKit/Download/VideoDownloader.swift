import Foundation

public struct DownloadProgress: Sendable {
    public let bytesWritten: Int64
    public let totalBytesExpected: Int64
    public let phase: Phase

    public enum Phase: String, Sendable {
        case downloadingVideo
        case downloadingAudio
        case downloadingVideoAndAudio
        case muxing
        case saving

        public var label: String {
            switch self {
            case .downloadingVideo: "Downloading video…"
            case .downloadingAudio: "Downloading audio…"
            case .downloadingVideoAndAudio: "Downloading video & audio…"
            case .muxing: "Combining video & audio…"
            case .saving: "Saving…"
            }
        }
    }

    public var fraction: Double {
        guard totalBytesExpected > 0 else { return 0 }
        return min(max(Double(bytesWritten) / Double(totalBytesExpected), 0), 1)
    }

    public var formattedBytes: String {
        let written = ByteCountFormatter.string(fromByteCount: bytesWritten, countStyle: .file)
        if totalBytesExpected > 0 {
            let total = ByteCountFormatter.string(fromByteCount: totalBytesExpected, countStyle: .file)
            return "\(written) / \(total)"
        }
        return written
    }

    public init(bytesWritten: Int64, totalBytesExpected: Int64, phase: Phase) {
        self.bytesWritten = bytesWritten
        self.totalBytesExpected = totalBytesExpected
        self.phase = phase
    }
}

public final class VideoDownloader: NSObject, @unchecked Sendable {
    public static let shared = VideoDownloader()

    private let lock = NSLock()
    private var activeTasks: [UUID: URLSessionDownloadTask] = [:]

    public static let defaultMobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    /// 9 MB HTTP Range chunks avoid CDN single-connection bitrate throttling on adaptive streams
    /// (typically 40x–75x faster than an un-ranged GET) while keeping Share Extension RAM minimal.
    public static let rangeChunkSizeBytes: Int64 = 9 * 1024 * 1024

    public func download(
        from remoteURL: URL,
        to destinationURL: URL,
        userAgent: String? = nil,
        referer: URL? = nil,
        expectedBytes: Int64? = nil,
        phase: DownloadProgress.Phase = .downloadingVideo,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        if Self.shouldUseChunkedRangeDownload(for: remoteURL) {
            return try await downloadInRangeChunks(
                from: remoteURL,
                to: destinationURL,
                userAgent: userAgent,
                referer: referer,
                expectedBytes: expectedBytes,
                phase: phase,
                onProgress: onProgress
            )
        }
        let result = try await downloadSingleRequest(
            from: remoteURL,
            to: destinationURL,
            userAgent: userAgent,
            referer: referer,
            rangeHeader: nil,
            phase: phase,
            onProgress: onProgress
        )
        return result.fileURL
    }

    public static func shouldUseChunkedRangeDownload(for url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "googlevideo.com" || host.hasSuffix(".googlevideo.com")
    }

    public static func parseTotalLength(fromContentRange header: String?) -> Int64? {
        guard let header else { return nil }
        // Format: "bytes 0-9437183/26455880"
        guard let slashIndex = header.lastIndex(of: "/") else { return nil }
        let totalStr = header[header.index(after: slashIndex)...].trimmingCharacters(in: .whitespaces)
        guard let total = Int64(totalStr), total > 0 else { return nil }
        return total
    }

    private func downloadInRangeChunks(
        from remoteURL: URL,
        to destinationURL: URL,
        userAgent: String?,
        referer: URL?,
        expectedBytes: Int64?,
        phase: DownloadProgress.Phase,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        let fm = FileManager.default
        let parentDir = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }

        let chunkTempURL = parentDir.appendingPathComponent(".\(UUID().uuidString).chunk")
        defer { try? fm.removeItem(at: chunkTempURL) }

        var offset: Int64 = 0
        var totalBytes: Int64 = max(expectedBytes ?? 0, 0)
        var didCreateDestination = false

        do {
            while true {
                try Task.checkCancellation()

                let chunkEnd: Int64 = if totalBytes > 0 {
                    min(offset + Self.rangeChunkSizeBytes - 1, totalBytes - 1)
                } else {
                    offset + Self.rangeChunkSizeBytes - 1
                }
                let rangeHeader = "bytes=\(offset)-\(chunkEnd)"
                let baseOffset = offset
                let knownTotalSnapshot = totalBytes

                let chunkResult = try await downloadSingleRequest(
                    from: remoteURL,
                    to: chunkTempURL,
                    userAgent: userAgent,
                    referer: referer,
                    rangeHeader: rangeHeader,
                    phase: phase
                ) { prog in
                    let reportedTotal = knownTotalSnapshot > 0
                        ? knownTotalSnapshot
                        : max(baseOffset + prog.totalBytesExpected, 0)
                    onProgress(DownloadProgress(
                        bytesWritten: baseOffset + prog.bytesWritten,
                        totalBytesExpected: reportedTotal,
                        phase: phase
                    ))
                }

                // Server ignored Range and sent the complete file in one 200 OK response.
                if chunkResult.statusCode == 200 && offset == 0 {
                    if fm.fileExists(atPath: destinationURL.path) {
                        try fm.removeItem(at: destinationURL)
                    }
                    try fm.moveItem(at: chunkTempURL, to: destinationURL)
                    let finalSize = Self.fileSize(at: destinationURL)
                    onProgress(DownloadProgress(
                        bytesWritten: finalSize,
                        totalBytesExpected: max(finalSize, totalBytes),
                        phase: phase
                    ))
                    return destinationURL
                }

                if let parsedTotal = Self.parseTotalLength(fromContentRange: chunkResult.contentRange) {
                    totalBytes = parsedTotal
                }

                let chunkBytes = Self.fileSize(at: chunkTempURL)
                guard chunkBytes > 0 else {
                    if totalBytes > 0 && offset >= totalBytes {
                        break
                    }
                    throw ExtractionError.downloadFailed("Download stalled before completing.")
                }

                if !didCreateDestination {
                    try fm.moveItem(at: chunkTempURL, to: destinationURL)
                    didCreateDestination = true
                } else {
                    try Self.appendFile(from: chunkTempURL, to: destinationURL)
                    try? fm.removeItem(at: chunkTempURL)
                }

                offset += chunkBytes
                onProgress(DownloadProgress(
                    bytesWritten: offset,
                    totalBytesExpected: max(totalBytes, offset),
                    phase: phase
                ))

                if totalBytes > 0 && offset >= totalBytes {
                    break
                }
                // Short chunk when total length wasn't advertised means EOF.
                if totalBytes <= 0 && chunkBytes < Self.rangeChunkSizeBytes {
                    break
                }
            }

            if totalBytes > 0 && offset < totalBytes {
                throw ExtractionError.downloadFailed("Download ended early (\(offset) of \(totalBytes) bytes received).")
            }
            guard didCreateDestination else {
                throw ExtractionError.downloadFailed("No media bytes received from server.")
            }
            return destinationURL
        } catch {
            try? fm.removeItem(at: destinationURL)
            throw error
        }
    }

    fileprivate struct SingleRequestResult: Sendable {
        let fileURL: URL
        let statusCode: Int
        let contentRange: String?
    }

    private func downloadSingleRequest(
        from remoteURL: URL,
        to destinationURL: URL,
        userAgent: String?,
        referer: URL?,
        rangeHeader: String?,
        phase: DownloadProgress.Phase,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> SingleRequestResult {
        let taskID = UUID()
        let delegate = SingleDownloadDelegate(
            destinationURL: destinationURL,
            phase: phase,
            onProgress: onProgress
        )

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60 * 20
        config.waitsForConnectivity = true
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)

        var request = URLRequest(url: remoteURL)
        request.setValue(userAgent ?? Self.defaultMobileUserAgent, forHTTPHeaderField: "User-Agent")
        if let referer {
            request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        }
        if let rangeHeader {
            request.setValue(rangeHeader, forHTTPHeaderField: "Range")
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.continuation = continuation
                let task = session.downloadTask(with: request)
                lock.lock()
                activeTasks[taskID] = task
                lock.unlock()
                delegate.onCleanup = { [weak self] in
                    self?.lock.lock()
                    self?.activeTasks.removeValue(forKey: taskID)
                    self?.lock.unlock()
                    session.finishTasksAndInvalidate()
                }
                task.resume()
            }
        } onCancel: {
            lock.lock()
            let task = activeTasks.removeValue(forKey: taskID)
            lock.unlock()
            task?.cancel()
            session.invalidateAndCancel()
        }
    }

    private static func fileSize(at url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
    }

    private static func appendFile(from sourceURL: URL, to destinationURL: URL) throws {
        let reader = try FileHandle(forReadingFrom: sourceURL)
        defer { try? reader.close() }
        let writer = try FileHandle(forWritingTo: destinationURL)
        defer { try? writer.close() }
        try writer.seekToEnd()

        let bufferSize = 256 * 1024
        while let data = try reader.read(upToCount: bufferSize), !data.isEmpty {
            try writer.write(contentsOf: data)
        }
    }
}

private final class SingleDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let phase: DownloadProgress.Phase
    private let onProgress: @Sendable (DownloadProgress) -> Void

    private let lock = NSLock()
    var continuation: CheckedContinuation<VideoDownloader.SingleRequestResult, Error>?
    var onCleanup: (() -> Void)?
    private var didFinish = false

    init(
        destinationURL: URL,
        phase: DownloadProgress.Phase,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) {
        self.destinationURL = destinationURL
        self.phase = phase
        self.onProgress = onProgress
    }

    private func complete(with result: Result<VideoDownloader.SingleRequestResult, Error>) {
        lock.lock()
        guard !didFinish else {
            lock.unlock()
            return
        }
        didFinish = true
        let cont = continuation
        continuation = nil
        let cleanup = onCleanup
        onCleanup = nil
        lock.unlock()

        cleanup?()
        cont?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(DownloadProgress(
            bytesWritten: totalBytesWritten,
            totalBytesExpected: totalBytesExpectedToWrite,
            phase: phase
        ))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let http = downloadTask.response as? HTTPURLResponse
        let statusCode = http?.statusCode ?? 200
        if let http, !(200..<300).contains(http.statusCode) {
            complete(with: .failure(ExtractionError.downloadFailed("Server returned HTTP \(http.statusCode).")))
            return
        }

        let expectedLength = downloadTask.response?.expectedContentLength ?? -1
        if expectedLength > 0,
           let attrs = try? FileManager.default.attributesOfItem(atPath: location.path),
           let actualSize = attrs[.size] as? Int64,
           actualSize < expectedLength {
            complete(with: .failure(ExtractionError.downloadFailed("Download ended early (\(actualSize) of \(expectedLength) bytes received).")))
            return
        }

        do {
            let fm = FileManager.default
            try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            let contentRange = http?.value(forHTTPHeaderField: "Content-Range")
            complete(with: .success(.init(
                fileURL: destinationURL,
                statusCode: statusCode,
                contentRange: contentRange
            )))
        } catch {
            complete(with: .failure(ExtractionError.fileSaveFailed(error.localizedDescription)))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled {
            complete(with: .failure(ExtractionError.cancelled))
        } else {
            complete(with: .failure(ExtractionError.downloadFailed(error.localizedDescription)))
        }
    }
}
