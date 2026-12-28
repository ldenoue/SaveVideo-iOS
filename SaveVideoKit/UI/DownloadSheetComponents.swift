import AVFoundation
import AVKit
import SwiftUI
import UIKit

public struct QualitySelectorView: View {
    public let variants: [VideoVariant]
    @Binding public var selectedVariant: VideoVariant?
    public let showHandoffBadge: Bool

    public init(
        variants: [VideoVariant],
        selectedVariant: Binding<VideoVariant?>,
        showHandoffBadge: Bool = false
    ) {
        self.variants = variants
        self._selectedVariant = selectedVariant
        self.showHandoffBadge = showHandoffBadge
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quality")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            VStack(spacing: 6) {
                ForEach(variants) { variant in
                    Button {
                        selectedVariant = variant
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: selectedVariant?.id == variant.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selectedVariant?.id == variant.id ? Color.accentColor : Color.secondary)
                                .font(.body.weight(.semibold))

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(variant.label)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)

                                    if showHandoffBadge && variant.requiresMuxing {
                                        Text("HD Mux")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.14), in: Capsule())
                                    }
                                }
                                if variant.kind == .audioOnly {
                                    Text("M4A Audio")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            if let size = variant.formattedSize {
                                Text(size)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            selectedVariant?.id == variant.id
                                ? Color.accentColor.opacity(0.12)
                                : Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(selectedVariant?.id == variant.id ? Color.accentColor.opacity(0.45) : .clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

public struct SaveVideoPrimaryButton: View {
    public let title: String
    public let systemImage: String
    public let isEnabled: Bool
    public let isDownloading: Bool
    public let progress: DownloadProgress?
    public let action: () -> Void

    public init(
        title: String = "Save Video",
        systemImage: String = "arrow.down.circle.fill",
        isEnabled: Bool = true,
        isDownloading: Bool = false,
        progress: DownloadProgress? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.isDownloading = isDownloading
        self.progress = progress
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if isDownloading {
                    ProgressView()
                        .tint(.white)
                    Text(downloadingCaption)
                        .monospacedDigit()
                } else {
                    Image(systemName: systemImage)
                    Text(title)
                }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(buttonForeground)
            .background(
                buttonBackground,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .buttonStyle(PrimaryActionButtonStyle())
        .disabled(isDownloading || !isEnabled)
    }

    private var downloadingCaption: String {
        guard let progress else { return "Downloading…" }
        switch progress.phase {
        case .muxing:
            return "Combining…"
        case .saving:
            return "Saving…"
        case .downloadingVideo, .downloadingAudio, .downloadingVideoAndAudio:
            if progress.totalBytesExpected > 0 {
                let pct = Int((progress.fraction * 100).rounded())
                return "Downloading \(pct)%"
            }
            return "Downloading…"
        }
    }

    private var buttonForeground: Color {
        if isDownloading || isEnabled {
            return .white
        }
        return Color(.secondaryLabel)
    }

    private var buttonBackground: Color {
        if isDownloading {
            return Color.accentColor.opacity(0.85)
        }
        return isEnabled ? Color.accentColor : Color(.systemGray5)
    }
}

private struct PrimaryActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1.0)
    }
}

public struct SavedVideoPreviewScreen: View {
    public let media: DownloadedTempMedia

    @State private var player: AVPlayer?
    @State private var showingShareSheet = false

    public init(media: DownloadedTempMedia) {
        self.media = media
    }

    public var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                Text("SAVED")
                    .font(.headline.weight(.bold))
                    .tracking(0.8)
                Spacer()
                Text("\(media.record.resolutionLabel) • \(media.record.formattedFileSize)")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if media.isAudioOnly {
                VStack(spacing: 12) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(Color.accentColor)
                    Text(media.record.title)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if let player {
                        VideoPlayer(player: player)
                            .frame(height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black)
                    if let player {
                        VideoPlayer(player: player)
                    } else {
                        ProgressView()
                            .tint(.white)
                    }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(media.record.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                if let author = media.record.author, !author.isEmpty {
                    Text(author)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                player?.pause()
                showingShareSheet = true
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .foregroundStyle(.white)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            Text("Share directly to any app, AirDrop, Files, or tap Save Video in the sheet to add to Photos.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .onAppear {
            if player == nil {
                configureAudioSessionForPlayback()
                let avPlayer = AVPlayer(url: media.fileURL)
                avPlayer.isMuted = false
                avPlayer.volume = 1.0
                self.player = avPlayer
                avPlayer.play()
            }
        }
        .onDisappear {
            stopPlayer()
        }
        .sheet(isPresented: $showingShareSheet) {
            ActivityShareSheet(items: [media.fileURL])
                .presentationDetents([.medium, .large])
        }
    }

    private func configureAudioSessionForPlayback() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    private func stopPlayer() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

public struct ActivityShareSheet: UIViewControllerRepresentable {
    public let items: [Any]

    public init(items: [Any]) {
        self.items = items
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.permittedArrowDirections = []
        }
        return controller
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

public struct DownloadProgressCard: View {
    public let progress: DownloadProgress
    public let onCancel: () -> Void

    public init(progress: DownloadProgress, onCancel: @escaping () -> Void) {
        self.progress = progress
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(progress.phase.label)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if progress.totalBytesExpected > 0 {
                    Text("\(Int((progress.fraction * 100).rounded()))%")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            if progress.totalBytesExpected > 0 {
                ProgressView(value: progress.fraction)
                    .tint(.accentColor)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                if progress.bytesWritten > 0 && progress.phase != .saving && progress.phase != .muxing {
                    Text(progress.formattedBytes)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .destructive, action: onCancel)
                    .font(.caption.weight(.semibold))
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
