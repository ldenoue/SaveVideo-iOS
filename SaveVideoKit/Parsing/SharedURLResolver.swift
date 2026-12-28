import Foundation
import UniformTypeIdentifiers

public enum SharedURLResolver {
    /// Extracts the first supported video URL (or t.co shortlink) from Share Extension items.
    /// Handles Safari web pages, X app links (often shared as plain text or URL), and YouTube app/Safari links.
    public static func resolveURL(from extensionItems: [Any]) async -> URL? {
        var fallbackURL: URL?

        for case let item as NSExtensionItem in extensionItems {
            let providers = item.attachments ?? []

            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier),
                   let plistURL = await loadURLFromPropertyList(provider) {
                    if URLParser.parse(plistURL) != nil {
                        return plistURL
                    }
                    fallbackURL = fallbackURL ?? plistURL
                }

                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let loadedURL = await loadURL(from: provider) {
                    if URLParser.parse(loadedURL) != nil {
                        return loadedURL
                    }
                    if URLParser.isShortenerURL(loadedURL) {
                        fallbackURL = fallbackURL ?? loadedURL
                    }
                }

                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let text = await loadText(from: provider),
                   let found = URLParser.extractFirstSupportedURL(from: text) {
                    if URLParser.parse(found) != nil {
                        return found
                    }
                    fallbackURL = fallbackURL ?? found
                }
            }

            if let attributed = item.attributedContentText?.string,
               let found = URLParser.extractFirstSupportedURL(from: attributed) {
                if URLParser.parse(found) != nil {
                    return found
                }
                fallbackURL = fallbackURL ?? found
            }
        }

        return fallbackURL
    }

    private static func loadURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let nsURL = item as? NSURL {
                    continuation.resume(returning: nsURL as URL)
                } else if let data = item as? Data,
                          let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else if let str = item as? String,
                          let url = URLParser.extractFirstSupportedURL(from: str) ?? URL(string: str) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func loadText(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                if let str = item as? String {
                    continuation.resume(returning: str)
                } else if let attr = item as? NSAttributedString {
                    continuation.resume(returning: attr.string)
                } else if let data = item as? Data, let str = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: str)
                } else if let url = item as? URL {
                    continuation.resume(returning: url.absoluteString)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func loadURLFromPropertyList(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.propertyList.identifier, options: nil) { item, _ in
                guard let dict = item as? [String: Any],
                      let results = dict[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any],
                      let rawURL = results["URL"] as? String ?? results["url"] as? String,
                      let url = URL(string: rawURL) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: url)
            }
        }
    }
}
