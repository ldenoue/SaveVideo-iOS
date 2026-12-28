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

    public func download(
        from remoteURL: URL,
        to destinationURL: URL,
        userAgent: String? = nil,
        referer: URL? = nil,
        phase: DownloadProgress.Phase = .downloadingVideo,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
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
}

private final class SingleDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let phase: DownloadProgress.Phase
    private let onProgress: @Sendable (DownloadProgress) -> Void

    private let lock = NSLock()
    var continuation: CheckedContinuation<URL, Error>?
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

    private func complete(with result: Result<URL, Error>) {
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
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            complete(with: .failure(ExtractionError.downloadFailed("Server returned HTTP \(http.statusCode).")))
            return
        }

        do {
            let fm = FileManager.default
            try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            complete(with: .success(destinationURL))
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
