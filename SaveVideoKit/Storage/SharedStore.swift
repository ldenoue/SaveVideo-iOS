import Foundation

public final class SharedStore: @unchecked Sendable {
    public static let shared = SharedStore()

    private let rootURL: URL
    private let queue = DispatchQueue(label: "com.appblit.savevideo.sharedstore", qos: .userInitiated)
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private var historyURL: URL {
        rootURL.appendingPathComponent("history.json")
    }

    private var pendingJobsURL: URL {
        rootURL.appendingPathComponent("pending_jobs.json")
    }

    public init(rootURL: URL = AppGroupConfig.storageRootURL) {
        self.rootURL = rootURL
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601

        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
    }

    // MARK: - Saved History

    public func loadHistory() -> [SavedVideoRecord] {
        queue.sync {
            read([SavedVideoRecord].self, from: historyURL) ?? []
        }
    }

    public func addHistoryRecord(_ record: SavedVideoRecord) {
        queue.sync {
            var records = read([SavedVideoRecord].self, from: historyURL) ?? []
            records.removeAll { $0.id == record.id }
            records.insert(record, at: 0)
            write(records, to: historyURL)
        }
    }

    public func removeHistoryRecord(id: UUID, deleteLocalFiles: Bool = true) {
        queue.sync {
            var records = read([SavedVideoRecord].self, from: historyURL) ?? []
            if let removed = records.first(where: { $0.id == id }), deleteLocalFiles {
                if let fileName = removed.localFileName {
                    let url = AppGroupConfig.downloadsDirectoryURL.appendingPathComponent(fileName)
                    try? FileManager.default.removeItem(at: url)
                }
                if let thumbName = removed.localThumbnailName {
                    let url = AppGroupConfig.thumbnailsDirectoryURL.appendingPathComponent(thumbName)
                    try? FileManager.default.removeItem(at: url)
                }
            }
            records.removeAll { $0.id == id }
            write(records, to: historyURL)
        }
    }

    public func clearAllHistory(deleteLocalFiles: Bool = true) {
        queue.sync {
            if deleteLocalFiles {
                try? FileManager.default.removeItem(at: AppGroupConfig.downloadsDirectoryURL)
                try? FileManager.default.removeItem(at: AppGroupConfig.thumbnailsDirectoryURL)
                try? FileManager.default.createDirectory(at: AppGroupConfig.downloadsDirectoryURL, withIntermediateDirectories: true)
                try? FileManager.default.createDirectory(at: AppGroupConfig.thumbnailsDirectoryURL, withIntermediateDirectories: true)
            }
            write([SavedVideoRecord](), to: historyURL)
        }
    }

    // MARK: - Pending Handoff Queue

    public func loadPendingJobs() -> [DownloadJob] {
        queue.sync {
            read([DownloadJob].self, from: pendingJobsURL) ?? []
        }
    }

    public func enqueueJob(_ job: DownloadJob) {
        queue.sync {
            var jobs = read([DownloadJob].self, from: pendingJobsURL) ?? []
            jobs.removeAll { $0.id == job.id }
            jobs.append(job)
            write(jobs, to: pendingJobsURL)
        }
    }

    public func updateJob(_ job: DownloadJob) {
        queue.sync {
            var jobs = read([DownloadJob].self, from: pendingJobsURL) ?? []
            if let index = jobs.firstIndex(where: { $0.id == job.id }) {
                jobs[index] = job
            } else {
                jobs.append(job)
            }
            write(jobs, to: pendingJobsURL)
        }
    }

    public func removeJob(id: UUID) {
        queue.sync {
            var jobs = read([DownloadJob].self, from: pendingJobsURL) ?? []
            jobs.removeAll { $0.id == id }
            write(jobs, to: pendingJobsURL)
        }
    }

    public func storageUsageBytes() -> Int64 {
        let fm = FileManager.default
        let dirs = [
            AppGroupConfig.downloadsDirectoryURL,
            AppGroupConfig.thumbnailsDirectoryURL,
            AppGroupConfig.temporaryDownloadsDirectoryURL
        ]
        var total: Int64 = 0
        for dir in dirs {
            guard let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
            ) else { continue }
            for case let fileURL as URL in enumerator {
                let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                if values?.isRegularFile == true, let size = values?.fileSize {
                    total += Int64(size)
                }
            }
        }
        return total
    }

    public func clearTemporaryCache() {
        try? FileManager.default.removeItem(at: AppGroupConfig.temporaryDownloadsDirectoryURL)
        try? FileManager.default.createDirectory(at: AppGroupConfig.temporaryDownloadsDirectoryURL, withIntermediateDirectories: true)
    }

    // MARK: - Helpers

    private func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? encoder.encode(value) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
