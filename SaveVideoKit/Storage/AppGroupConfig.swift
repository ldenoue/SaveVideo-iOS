import Foundation

public enum AppGroupConfig {
    /// Update this identifier (and both .entitlements files) when signing with your Apple Developer Team.
    public static let appGroupIdentifier = "group.com.appblit.savevideo"
    public static let appBundleIdentifier = "com.appblit.savevideo"
    public static let shareExtensionBundleIdentifier = "com.appblit.savevideo.share"
    public static let urlScheme = "savevideo"

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    public static var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }

    public static var documentsFallbackURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    public static var storageRootURL: URL {
        let base = sharedContainerURL ?? documentsFallbackURL
        let root = base.appendingPathComponent("SaveVideo", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    public static var downloadsDirectoryURL: URL {
        let dir = storageRootURL.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var thumbnailsDirectoryURL: URL {
        let dir = storageRootURL.appendingPathComponent("Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var temporaryDownloadsDirectoryURL: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SaveVideoTemp", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func handoffURL(jobID: UUID) -> URL? {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = "handoff"
        components.queryItems = [URLQueryItem(name: "id", value: jobID.uuidString)]
        return components.url
    }

    public static func parseHandoffJobID(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == urlScheme else { return nil }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        if components.host?.lowercased() == "handoff",
           let rawID = components.queryItems?.first(where: { $0.name == "id" })?.value,
           let id = UUID(uuidString: rawID) {
            return id
        }
        return nil
    }

    public static func parseDownloadSourceURL(from deepLink: URL) -> URL? {
        guard deepLink.scheme?.lowercased() == urlScheme else { return nil }
        guard let components = URLComponents(url: deepLink, resolvingAgainstBaseURL: false) else { return nil }
        if components.host?.lowercased() == "save",
           let raw = components.queryItems?.first(where: { $0.name == "url" })?.value,
           let target = URL(string: raw) {
            return target
        }
        return nil
    }
}
