# SaveVideo for X (iOS)

Native SwiftUI iOS app + Share Extension (`SaveVideoShare`) for saving videos from **X** completely on-device with no backend server required.

## Architecture

- **`SaveVideoKit`** (shared dynamic framework, `APPLICATION_EXTENSION_API_ONLY=YES`)
  - **URL Parsing (`URLParser`, `SharedURLResolver`)**: Accepts links shared from X, Twitter, `t.co`, `fxtwitter`/`vxtwitter`/`fixupx`, and Safari web pages (URL, plain text, or property list).
  - **On-Device Extractor (`XExtractor`)**: Resolves direct MP4 video/GIF variants via FxTwitter API with Twitter Syndication fallback (including multi-video posts and quoted video posts).
  - **Download & Save (`VideoDownloader`, `SaveService`)**:
    - Streams downloads with live progress and cancellation.
    - Persists saved videos and thumbnails into the shared App Group library (`group.com.appblit.savevideo`) so downloads from both the Share Extension and main app appear immediately in **Saved Videos**.
- **`SaveVideoShare`** (iOS Share Extension)
  - SwiftUI sheet hosted in `ShareViewController`.
  - Resolves video quality options, downloads in-sheet, plays back with audio, and lets you share directly or revisit the saved video in the main app.
- **`SaveVideo`** (Main SwiftUI App)
  - Paste an X post link directly, browse & play **Saved Videos** (with native swipe-to-delete and Share), and a quick tip for pinning the Share Extension.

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
5. Open X or Safari → tap **Share** → pick **SaveVideo**.
