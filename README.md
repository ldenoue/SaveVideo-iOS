<p align="center">
  <img src="SaveVideo/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="Save Video for X App Icon" width="110" />
</p>

<h1 align="center">Save Video for X</h1>

<p align="center">
  <strong>Fast, private HD video downloader & offline player for iPhone and iPad.</strong><br />
  Save videos from X in up to 1080p MP4 with one tap — no login, no ads, no tracking.
</p>

<p align="center">
  <a href="#features">Features</a> •
  <a href="#how-to-use">How to Use</a> •
  <a href="#screenshots">Screenshots</a> •
  <a href="#support">Support &amp; FAQ</a> •
  <a href="#privacy">Privacy Policy</a>
</p>

---

## Screenshots

<table>
  <tr>
    <td align="center">
      <img src="AppStoreScreenshots/iPhone/01_Save_Videos_from_X.png" alt="Save Videos from X" width="260" />
    </td>
    <td align="center">
      <img src="AppStoreScreenshots/iPhone/02_Pick_Your_Quality.png" alt="Pick Your Quality" width="260" />
    </td>
    <td align="center">
      <img src="AppStoreScreenshots/iPhone/03_Watch_and_Share.png" alt="Watch and Share Anywhere" width="260" />
    </td>
  </tr>
</table>

---

## Features

- **One-Tap Share Extension** — Tap **Share** on any video post in X or Safari and pick **SaveVideo** without switching apps.
- **Paste Link Mode** — Copy any X post URL, open **Save Video for X**, paste, and tap **Find Video**.
- **Choose Your Quality** — Pick from available MP4 resolutions up to **1080p HD** (`1080p`, `720p`, `360p`, `270p`) before downloading.
- **Offline Saved Videos Library** — Every download is saved locally on your device with duration, resolution, and file size at a glance. Swipe left on any row to delete.
- **Watch & Share Anywhere** — Play saved clips offline with full audio, or tap **Share** to save to **Photos**, send via **AirDrop**, export to **Files**, or share in any app.
- **Native iPhone & iPad Experience** — Built with SwiftUI for iOS and iPadOS with full Light and Dark Mode support.
- **Private by Design** — No account or sign-in required, no ads, no analytics, and no third-party backend servers.

---

## How to Use

### Option 1: Using the Share Extension (Fastest)
1. Open any video post in **X** or **Safari** and tap **Share**.
2. Choose **SaveVideo** from the app row.
3. Pick your preferred video quality and tap **Save Video**.
4. Once saved, play it immediately, tap **Share** (or **Save Video** in the share sheet to add to Photos), or find it later in your **Saved Videos** list inside the app.

> **Tip — Pin SaveVideo to Favorites:** Don't see SaveVideo right away in the Share menu? Scroll the app row all the way to the right, tap **More**, tap **Edit**, and tap **+** next to **SaveVideo** so it always appears up front.

### Option 2: Pasting a Link in the App
1. Copy the link to any public X video post.
2. Open **Save Video for X**, tap **Paste**, and tap **Find Video**.
3. Pick a resolution and tap **Save Video**.

---

<a id="support"></a>
## Support & FAQ

Need help, found a bug, or have a feature request?

- **Report an Issue or Ask a Question:** [Open a Support Ticket on GitHub](https://github.com/ldenoue/SaveVideo-iOS/issues/new)

### Frequently Asked Questions

**Why doesn't SaveVideo show up in my Share sheet?**  
iOS hides newly installed Share Extensions until you enable or pin them. Open the Share menu on any post, scroll the app icons row to the right, tap **More**, tap **Edit**, and toggle **SaveVideo** on (or tap **+** to add it to Favorites).

**How do I save a video to my Photos library?**  
After downloading a video (or by tapping any clip in **Saved Videos**), tap the blue **Share** button and select **Save Video** in the iOS share sheet.

**Why couldn't a video be loaded?**  
Save Video for X supports publicly accessible X video and GIF posts without requiring you to sign in. Posts from private/protected accounts, deleted posts, or posts without video media cannot be fetched.

**Where are my saved videos stored, and how do I free up space?**  
Videos are stored locally on your device inside the app's Saved Videos library. Swipe left on any video in the list (or open it and tap the trash icon) to permanently delete the file from your device.

**Does it work on iPad?**  
Yes — Save Video for X is a universal app built natively for both iPhone and iPad (iOS / iPadOS 17.0 and later).

---

<a id="privacy"></a>
## Privacy Policy

**Effective Date:** December 28, 2026  
**Developer:** AppBlit LLC

Save Video for X is designed to respect your privacy:

- **No Personal Data Collected:** We do not collect, store, sell, or share any personal information, usage analytics, crash telemetry, or advertising identifiers.
- **No Accounts or Login:** You never need to create an account or sign in to X to use the app.
- **On-Device Processing:** All link resolution, video downloads, and local library storage happen directly on your device. Saved videos remain solely on your device unless you explicitly choose to share them.
- **Photos Access:** If you choose to save a video to your Photos library via the iOS Share Sheet, iOS handles that permission directly on your device. Save Video for X never reads your existing photo library.

If you have any privacy questions, please reach out via [GitHub Issues](https://github.com/ldenoue/SaveVideo-iOS/issues).

---

## Disclaimer

Save Video for X is an independent utility app developed by AppBlit LLC and is not affiliated with, endorsed by, or sponsored by X Corp. Please respect copyright and content creators' rights, and only download videos you have permission to save.

---

<details>
<summary><strong>For Developers: Architecture &amp; Building from Source</strong></summary>

### Architecture

- **`SaveVideoKit`** (shared dynamic framework, `APPLICATION_EXTENSION_API_ONLY=YES`)
  - **URL Parsing (`URLParser`, `SharedURLResolver`)**: Accepts links shared from X, Twitter, `t.co`, `fxtwitter`/`vxtwitter`/`fixupx`, and Safari web pages.
  - **On-Device Extractor (`XExtractor`)**: Resolves direct MP4 video/GIF variants via FxTwitter API with Twitter Syndication fallback (including multi-video posts and quoted video posts).
  - **Download & Save (`VideoDownloader`, `SaveService`)**: Streams downloads with live progress and persists saved videos + thumbnails into the shared App Group library (`group.com.appblit.savevideo`).
- **`SaveVideoShare`** — SwiftUI iOS Share Extension hosted in `ShareViewController`.
- **`SaveVideo`** — Main universal SwiftUI app for iPhone and iPad.

### Opening & Running in Xcode

The Xcode project is generated via [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`:

```bash
xcodegen generate
open SaveVideo.xcodeproj
```

1. Select your **Development Team** under **Signing & Capabilities** for `SaveVideo`, `SaveVideoShare`, and `SaveVideoKit`.
2. Update the **Bundle Identifier** (`com.appblit.savevideo`) and **App Group** (`group.com.appblit.savevideo`) in `project.yml`, both `.entitlements` files, and `SaveVideoKit/Storage/AppGroupConfig.swift` if signing under a different team.
3. Build and run the `SaveVideo` scheme on iPhone or iPad.

</details>
