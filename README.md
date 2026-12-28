# SaveVideo (iOS)

Native SwiftUI iOS app + Share Extension (`SaveVideoShare`) for saving videos from **X / Twitter** and **YouTube** completely on-device with no backend server required.

## Architecture

- **`SaveVideoKit`** (shared dynamic framework, `APPLICATION_EXTENSION_API_ONLY=YES`)
  - **URL Parsing (`URLParser`, `SharedURLResolver`)**: Accepts links shared from X, Twitter, `t.co`, `fxtwitter`/`vxtwitter`, YouTube app, YouTube Shorts, `youtu.be`, and Safari web pages (URL, plain text, or property list).
  - **On-Device Extractors**:
    - `XExtractor`: Resolves direct MP4 video/GIF variants via FxTwitter API with Twitter Syndication fallback (including multi-video tweets and quoted video tweets).
    - `YouTubeExtractor`: Resolves direct MP4 progressive streams, adaptive H.264 + AAC streams (for 1080p+ on-device muxing), and M4A audio-only streams via YouTube InnerTube (`IOS` → `ANDROID` → `WEB_EMBEDDED_PLAYER` fallback chain).
  - **Download, Mux & Save (`VideoDownloader`, `MediaMuxer`, `SaveService`)**:
    - Streams downloads with live progress and cancellation.
    - Uses `AVFoundation` (`AVMutableComposition` + `AVAssetExportSession` passthrough) to mux adaptive HD video + audio on-device.
    - Saves to **Photos**, **Files (App Library)**, or **Both**, asking the user each time in the Share Extension sheet.
  - **Shared App Group Storage (`SharedStore`, `AppGroupConfig`)**: Shares download history, local files, and handoff queue between the Share Extension and the main app via `group.com.savevideo.app`.
- **`SaveVideoShare`** (iOS Share Extension)
  - SwiftUI sheet hosted in `ShareViewController`.
  - Resolves video metadata, lets you pick clip (if multi-video), quality, and destination (**Photos**, **Files**, or **Both**), and downloads right in the sheet—or hands off large/HD muxed downloads to the main app via `savevideo://handoff?id=<UUID>`.
- **`SaveVideo`** (Main SwiftUI App)
  - Paste URL bar, optional clipboard auto-detection, active handoff queue with progress/retry, searchable saved history, built-in `AVPlayer` playback, re-save to Photos, Export to Files, Share sheet, and Settings.

## Opening & Running in Xcode

The Xcode project is generated via [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`:

```bash
xcodegen generate
open SaveVideo.xcodeproj
```

### Signing on a Physical iPhone

1. Open `SaveVideo.xcodeproj` in Xcode.
2. Select your **Development Team** under **Signing & Capabilities** for all three targets: `SaveVideo`, `SaveVideoShare`, and `SaveVideoKit`.
3. Update the **Bundle Identifier** prefix (e.g. `com.yourname.savevideo`) and the **App Group** identifier (`group.com.yourname.savevideo`) in:
   - `SaveVideo/SaveVideo.entitlements`
   - `SaveVideoShare/SaveVideoShare.entitlements`
   - `SaveVideoKit/Storage/AppGroupConfig.swift` (`appGroupIdentifier`)
4. Build and run the `SaveVideo` scheme on your device.
5. Open X, YouTube, or Safari → tap **Share** → pick **SaveVideo**.
