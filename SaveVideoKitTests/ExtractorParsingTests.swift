import XCTest
@testable import SaveVideoKit

final class ExtractorParsingTests: XCTestCase {
    func testParsesFxTwitterResponseWithMultipleVariants() throws {
        let json = """
        {
          "code": 200,
          "message": "OK",
          "tweet": {
            "id": "1840001234567890123",
            "url": "https://x.com/nasa/status/1840001234567890123",
            "text": "Rocket launch footage https://t.co/abcd1234",
            "author": {
              "name": "NASA",
              "screen_name": "NASA"
            },
            "media": {
              "videos": [
                {
                  "id": "vid1",
                  "url": "https://video.twimg.com/ext_tw_video/1/pu/vid/avc1/1280x720/high.mp4",
                  "thumbnail_url": "https://pbs.twimg.com/ext_tw_video_thumb/1/img/thumb.jpg",
                  "duration": 42.5,
                  "width": 1280,
                  "height": 720,
                  "type": "video",
                  "formats": [
                    {
                      "url": "https://video.twimg.com/ext_tw_video/1/pu/pl/master.m3u8",
                      "container": "m3u8",
                      "mime_type": "application/x-mpegURL"
                    },
                    {
                      "url": "https://video.twimg.com/ext_tw_video/1/pu/vid/avc1/640x360/low.mp4",
                      "bitrate": 832000,
                      "container": "mp4",
                      "mime_type": "video/mp4"
                    },
                    {
                      "url": "https://video.twimg.com/ext_tw_video/1/pu/vid/avc1/1280x720/high.mp4",
                      "bitrate": 2176000,
                      "container": "mp4",
                      "mime_type": "video/mp4"
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let meta = try XExtractor.parseFxTwitterResponse(
            Data(json.utf8),
            sourceURL: URL(string: "https://x.com/i/status/1840001234567890123")!
        )

        XCTAssertEqual(meta.platform, .x)
        XCTAssertEqual(meta.title, "Rocket launch footage")
        XCTAssertEqual(meta.authorHandle, "NASA")
        XCTAssertEqual(meta.items.count, 1)
        XCTAssertEqual(meta.items[0].variants.count, 2)
        XCTAssertEqual(meta.items[0].variants[0].height, 720)
        XCTAssertEqual(meta.items[0].variants[1].height, 360)
    }

    func testParsesSyndicationResponse() throws {
        let json = """
        {
          "id_str": "1840001234567890123",
          "text": "Syndication test clip https://t.co/xyz",
          "user": { "name": "Test User", "screen_name": "testuser" },
          "mediaDetails": [
            {
              "id_str": "media1",
              "type": "video",
              "media_url_https": "https://pbs.twimg.com/thumb.jpg",
              "originalInfo": { "width": 1920, "height": 1080 },
              "videoInfo": {
                "duration_millis": 15000,
                "variants": [
                  { "content_type": "application/x-mpegURL", "url": "https://video.twimg.com/pl.m3u8" },
                  { "bitrate": 2176000, "content_type": "video/mp4", "url": "https://video.twimg.com/vid/1280x720/clip.mp4" },
                  { "bitrate": 632000, "content_type": "video/mp4", "url": "https://video.twimg.com/vid/640x360/clip.mp4" }
                ]
              }
            }
          ]
        }
        """

        let meta = try XExtractor.parseSyndicationResponse(
            Data(json.utf8),
            sourceURL: URL(string: "https://x.com/i/status/1840001234567890123")!
        )

        XCTAssertEqual(meta.title, "Syndication test clip")
        XCTAssertEqual(meta.items.count, 1)
        XCTAssertEqual(meta.items[0].duration, 15.0)
        XCTAssertEqual(meta.items[0].variants.first?.width, 1280)
        XCTAssertEqual(meta.items[0].variants.first?.height, 720)
    }

    func testParsesYouTubePlayerResponseWithProgressiveAdaptiveAndAudio() throws {
        let json = """
        {
          "playabilityStatus": { "status": "OK" },
          "videoDetails": {
            "videoId": "dQw4w9WgXcQ",
            "title": "Sample YouTube Video",
            "author": "Sample Channel",
            "lengthSeconds": "213",
            "thumbnail": {
              "thumbnails": [
                { "url": "https://i.ytimg.com/vi/dQw4w9WgXcQ/default.jpg", "width": 120, "height": 90 },
                { "url": "https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg", "width": 1280, "height": 720 }
              ]
            }
          },
          "streamingData": {
            "formats": [
              {
                "itag": 18,
                "url": "https://rr1.googlevideo.com/videoplayback?itag=18",
                "mimeType": "video/mp4; codecs=\\"avc1.42001E, mp4a.40.2\\"",
                "bitrate": 500000,
                "width": 640,
                "height": 360,
                "fps": 30,
                "qualityLabel": "360p",
                "contentLength": "12000000"
              }
            ],
            "adaptiveFormats": [
              {
                "itag": 137,
                "url": "https://rr1.googlevideo.com/videoplayback?itag=137",
                "mimeType": "video/mp4; codecs=\\"avc1.640028\\"",
                "bitrate": 3200000,
                "width": 1920,
                "height": 1080,
                "fps": 30,
                "qualityLabel": "1080p",
                "contentLength": "48000000"
              },
              {
                "itag": 140,
                "url": "https://rr1.googlevideo.com/videoplayback?itag=140",
                "mimeType": "audio/mp4; codecs=\\"mp4a.40.2\\"",
                "bitrate": 128000,
                "averageBitrate": 128000,
                "contentLength": "3200000"
              }
            ]
          }
        }
        """

        let meta = try YouTubeExtractor.parsePlayerResponse(
            Data(json.utf8),
            videoID: "dQw4w9WgXcQ",
            sourceURL: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!,
            clientName: "ANDROID_VR",
            userAgent: YouTubeExtractor.InnerTubeClientProfile.androidVR.userAgent,
            referer: nil
        )

        XCTAssertEqual(meta.platform, .youtube)
        XCTAssertEqual(meta.title, "Sample YouTube Video")
        XCTAssertEqual(meta.thumbnailURL?.absoluteString, "https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg")

        let variants = meta.items[0].variants
        XCTAssertEqual(variants.count, 3)

        // Highest video quality first: 1080p adaptive muxed
        XCTAssertEqual(variants[0].height, 1080)
        XCTAssertEqual(variants[0].kind, .adaptiveMuxed)
        XCTAssertNotNil(variants[0].audioURL)
        XCTAssertEqual(variants[0].contentLength, 51_200_000)
        XCTAssertEqual(variants[0].clientTag, "ANDROID_VR")
        XCTAssertEqual(variants[0].userAgent, YouTubeExtractor.InnerTubeClientProfile.androidVR.userAgent)
        XCTAssertNil(variants[0].referer)

        // Progressive 360p second
        XCTAssertEqual(variants[1].height, 360)
        XCTAssertEqual(variants[1].kind, .progressive)
        XCTAssertEqual(variants[1].clientTag, "ANDROID_VR")

        // Audio-only last
        XCTAssertEqual(variants[2].kind, .audioOnly)
        XCTAssertEqual(variants[2].container, "m4a")
        XCTAssertEqual(variants[2].clientTag, "ANDROID_VR")
    }

    func testHTTP403ErrorDetection() {
        XCTAssertTrue(ExtractionError.downloadFailed("Server returned HTTP 403.").isHTTP403)
        XCTAssertTrue(ExtractionError.networkFailure("Video service returned HTTP 403.").isHTTP403)
        XCTAssertFalse(ExtractionError.downloadFailed("Server returned HTTP 404.").isHTTP403)
        XCTAssertFalse(ExtractionError.cancelled.isHTTP403)
    }

    func testYouTubePrefersDefaultOriginalAudioOverAutoDubbed() throws {
        let json = """
        {
          "playabilityStatus": { "status": "OK" },
          "videoDetails": {
            "videoId": "XZcVa0TcgEE",
            "title": "Multi-language Video",
            "author": "Creator",
            "lengthSeconds": "600"
          },
          "streamingData": {
            "adaptiveFormats": [
              {
                "itag": 137,
                "url": "https://rr1.googlevideo.com/videoplayback?itag=137",
                "mimeType": "video/mp4; codecs=\\"avc1.640028\\"",
                "bitrate": 3200000,
                "width": 1920,
                "height": 1080,
                "fps": 30,
                "qualityLabel": "1080p",
                "contentLength": "48000000"
              },
              {
                "itag": 140,
                "url": "https://rr1.googlevideo.com/videoplayback?itag=140&lang=ar",
                "mimeType": "audio/mp4; codecs=\\"mp4a.40.2\\"",
                "bitrate": 135000,
                "averageBitrate": 135000,
                "contentLength": "3300000",
                "audioTrack": {
                  "displayName": "Arabic",
                  "id": "ar.10",
                  "audioIsDefault": false,
                  "isAutoDubbed": true
                }
              },
              {
                "itag": 140,
                "url": "https://rr1.googlevideo.com/videoplayback?itag=140&lang=en",
                "mimeType": "audio/mp4; codecs=\\"mp4a.40.2\\"",
                "bitrate": 128000,
                "averageBitrate": 128000,
                "contentLength": "3200000",
                "audioTrack": {
                  "displayName": "English (US) original",
                  "id": "en-US.4",
                  "audioIsDefault": true,
                  "isAutoDubbed": false
                }
              }
            ]
          }
        }
        """

        let meta = try YouTubeExtractor.parsePlayerResponse(
            Data(json.utf8),
            videoID: "XZcVa0TcgEE",
            sourceURL: URL(string: "https://www.youtube.com/watch?v=XZcVa0TcgEE")!,
            clientName: "IOS"
        )

        let muxed = try XCTUnwrap(meta.items.first?.variants.first(where: { $0.kind == .adaptiveMuxed }))
        XCTAssertEqual(muxed.audioURL?.absoluteString, "https://rr1.googlevideo.com/videoplayback?itag=140&lang=en")
    }

    func testNormalizeFragmentedMP4HeaderZerosMoovDurationOnlyWhenMvexPresent() throws {
        func makeBox(_ type: String, payload: [UInt8]) -> [UInt8] {
            let total = UInt32(8 + payload.count)
            let sizeBytes: [UInt8] = [
                UInt8((total >> 24) & 0xff),
                UInt8((total >> 16) & 0xff),
                UInt8((total >> 8) & 0xff),
                UInt8(total & 0xff)
            ]
            return sizeBytes + Array(type.utf8) + payload
        }

        // Version-0 mvhd box (32 bytes payload: version+flags(4), ctime(4), mtime(4), timescale(4), duration(4), rest(12))
        var mvhdPayload = [UInt8](repeating: 0, count: 32)
        mvhdPayload[15] = 1 // timescale = 1
        mvhdPayload[19] = 42 // duration = 42
        let mvhd = makeBox("mvhd", payload: mvhdPayload)
        let mvex = makeBox("mvex", payload: [UInt8](repeating: 0, count: 8))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SaveVideoMuxHeaderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Fragmented MP4 (has mvex): mvhd duration should be zeroed
        let fragFile = tempDir.appendingPathComponent("frag.mp4")
        let fragData = Data(makeBox("moov", payload: mvhd + mvex))
        try fragData.write(to: fragFile)
        MediaMuxer.normalizeFragmentedMP4HeaderIfNeeded(at: fragFile)
        let patchedFrag = [UInt8](try Data(contentsOf: fragFile))
        // moov(8) + mvhd header(8) + version/flags(4) + ctime(4) + mtime(4) + timescale(4) = offset 32..35
        XCTAssertEqual(Array(patchedFrag[32..<36]), [0, 0, 0, 0])

        // 2. Regular MP4 (no mvex): mvhd duration must remain untouched
        let regularFile = tempDir.appendingPathComponent("regular.mp4")
        let regularData = Data(makeBox("moov", payload: mvhd))
        try regularData.write(to: regularFile)
        MediaMuxer.normalizeFragmentedMP4HeaderIfNeeded(at: regularFile)
        let untouched = [UInt8](try Data(contentsOf: regularFile))
        XCTAssertEqual(Array(untouched[32..<36]), [0, 0, 0, 42])
    }

    func testChunkedRangeDownloadHelpers() {
        XCTAssertTrue(VideoDownloader.shouldUseChunkedRangeDownload(
            for: URL(string: "https://rr1---sn-abc.googlevideo.com/videoplayback?itag=136")!
        ))
        XCTAssertFalse(VideoDownloader.shouldUseChunkedRangeDownload(
            for: URL(string: "https://video.twimg.com/ext_tw_video/1/pu/vid/1280x720/clip.mp4")!
        ))
        XCTAssertEqual(
            VideoDownloader.parseTotalLength(fromContentRange: "bytes 0-9437183/26455880"),
            26_455_880
        )
        XCTAssertNil(VideoDownloader.parseTotalLength(fromContentRange: "bytes 0-100/*"))
        XCTAssertNil(VideoDownloader.parseTotalLength(fromContentRange: nil))
    }

    func testQualityPresetSelection() {
        let v1080 = VideoVariant(id: "1080", label: "1080p", width: 1920, height: 1080, kind: .adaptiveMuxed, videoURL: URL(string: "https://example.com/1080.mp4")!, audioURL: URL(string: "https://example.com/a.m4a")!)
        let v720 = VideoVariant(id: "720", label: "720p", width: 1280, height: 720, kind: .progressive, videoURL: URL(string: "https://example.com/720.mp4")!)
        let v360 = VideoVariant(id: "360", label: "360p", width: 640, height: 360, kind: .progressive, videoURL: URL(string: "https://example.com/360.mp4")!)
        let audio = VideoVariant(id: "a", label: "Audio", kind: .audioOnly, videoURL: URL(string: "https://example.com/a.m4a")!)

        let variants = [v1080, v720, v360, audio]

        XCTAssertEqual(QualityPreset.best.selectVariant(from: variants, preferProgressive: false)?.id, "1080")
        XCTAssertEqual(QualityPreset.best.selectVariant(from: variants, preferProgressive: true)?.id, "720")
        XCTAssertEqual(QualityPreset.p720.selectVariant(from: variants, preferProgressive: false)?.id, "720")
        XCTAssertEqual(QualityPreset.dataSaver.selectVariant(from: variants, preferProgressive: false)?.id, "360")
    }

    func testSharedStoreHistoryAndQueuePersistence() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SaveVideoStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SharedStore(rootURL: tempDir)
        let record = SavedVideoRecord(
            platform: .x,
            sourceURL: URL(string: "https://x.com/i/status/123456")!,
            title: "Test Video",
            resolutionLabel: "720p",
            fileSizeBytes: 1_024_000,
            destination: .photos
        )

        store.addHistoryRecord(record)
        XCTAssertEqual(store.loadHistory().count, 1)
        XCTAssertEqual(store.loadHistory().first?.id, record.id)

        let job = DownloadJob(
            sourceURL: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!,
            platform: .youtube,
            title: "Queued Video",
            destination: .both
        )
        store.enqueueJob(job)
        XCTAssertEqual(store.loadPendingJobs().count, 1)
        store.removeJob(id: job.id)
        XCTAssertTrue(store.loadPendingJobs().isEmpty)
    }

    func testDownloadedTempMediaEraseFromDisk() throws {
        let tempDir = AppGroupConfig.temporaryDownloadsDirectoryURL
            .appendingPathComponent("TestErase-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let videoFile = tempDir.appendingPathComponent("clip.mp4")
        try Data("fake-mp4-bytes".utf8).write(to: videoFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: videoFile.path))

        let record = SavedVideoRecord(
            platform: .x,
            sourceURL: URL(string: "https://x.com/i/status/123456")!,
            title: "Temp Clip",
            resolutionLabel: "720p",
            fileSizeBytes: 14,
            destination: .photos
        )
        let media = DownloadedTempMedia(
            fileURL: videoFile,
            tempDirectoryURL: tempDir,
            record: record,
            isAudioOnly: false
        )

        media.eraseFromDisk()
        XCTAssertFalse(FileManager.default.fileExists(atPath: videoFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.path))
    }
}
