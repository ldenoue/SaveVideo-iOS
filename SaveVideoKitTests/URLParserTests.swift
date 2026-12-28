import XCTest
@testable import SaveVideoKit

final class URLParserTests: XCTestCase {
    func testParsesStandardXAndTwitterStatusURLs() {
        let urls = [
            "https://x.com/apple/status/1840001234567890123",
            "https://twitter.com/jack/status/1840001234567890123?s=20&t=abc",
            "https://mobile.x.com/i/status/1840001234567890123",
            "https://x.com/i/web/status/1840001234567890123/video/1",
            "https://fxtwitter.com/user/status/1840001234567890123",
            "https://vxtwitter.com/user/statuses/1840001234567890123"
        ]

        for raw in urls {
            let url = URL(string: raw)!
            let parsed = URLParser.parse(url)
            XCTAssertEqual(parsed, .xPost(id: "1840001234567890123", canonicalURL: URL(string: "https://x.com/i/status/1840001234567890123")!), "Failed for \(raw)")
        }
    }

    func testParsesYouTubeURLVariants() {
        let urls = [
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://m.youtube.com/watch?v=dQw4w9WgXcQ&feature=youtu.be",
            "https://youtu.be/dQw4w9WgXcQ?si=xyz123",
            "https://www.youtube.com/shorts/dQw4w9WgXcQ",
            "https://youtube.com/embed/dQw4w9WgXcQ",
            "https://www.youtube.com/live/dQw4w9WgXcQ?t=42",
            "https://music.youtube.com/watch?v=dQw4w9WgXcQ"
        ]

        for raw in urls {
            let url = URL(string: raw)!
            let parsed = URLParser.parse(url)
            XCTAssertEqual(parsed, .youTubeVideo(id: "dQw4w9WgXcQ", canonicalURL: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!), "Failed for \(raw)")
        }
    }

    func testRejectsUnsupportedURLs() {
        let invalid = [
            "https://example.com/video/123",
            "https://x.com/home",
            "https://youtube.com/@channel",
            "https://youtu.be/short"
        ]

        for raw in invalid {
            let url = URL(string: raw)!
            XCTAssertNil(URLParser.parse(url), "Should reject \(raw)")
        }
    }

    func testExtractsURLFromSharedText() {
        let sharedFromX = "Check out this clip! https://x.com/nasa/status/1777777777777777777?s=46"
        let extracted = URLParser.extractFirstSupportedURL(from: sharedFromX)
        XCTAssertEqual(extracted?.absoluteString, "https://x.com/nasa/status/1777777777777777777?s=46")

        let sharedShortlink = "Watch https://t.co/abc123XYZ"
        let shortExtracted = URLParser.extractFirstSupportedURL(from: sharedShortlink)
        XCTAssertEqual(shortExtracted?.absoluteString, "https://t.co/abc123XYZ")
        XCTAssertTrue(URLParser.isShortenerURL(shortExtracted!))
    }

    func testHandoffDeepLinkRoundTrip() {
        let id = UUID()
        let url = AppGroupConfig.handoffURL(jobID: id)
        XCTAssertNotNil(url)
        XCTAssertEqual(AppGroupConfig.parseHandoffJobID(from: url!), id)
    }
}
