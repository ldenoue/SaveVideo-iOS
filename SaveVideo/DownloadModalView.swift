import SaveVideoKit
import SwiftUI

struct DownloadModalView: View {
    let sourceURL: URL
    let onCompleted: (SavedVideoRecord) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var isLoading = true
    @State private var metadata: VideoMetadata?
    @State private var selectedItemIndex = 0
    @State private var selectedVariant: VideoVariant?
    @State private var isDownloading = false
    @State private var progress = DownloadProgress(bytesWritten: 0, totalBytesExpected: 0, phase: .downloadingVideo)
    @State private var savedMedia: DownloadedTempMedia?
    @State private var errorMessage: String?
    @State private var downloadTask: Task<Void, Never>?

    private let settings = AppSettings.shared

    private var currentItem: VideoMediaItem? {
        guard let metadata, !metadata.items.isEmpty else { return nil }
        let idx = min(max(selectedItemIndex, 0), metadata.items.count - 1)
        return metadata.items[idx]
    }

    private var visibleVariants: [VideoVariant] {
        guard let item = currentItem else { return [] }
        return settings.includeAudioOnlyOption
            ? item.variants
            : item.variants.filter { $0.kind != .audioOnly }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let savedMedia {
                        SavedVideoPreviewScreen(media: savedMedia)
                    } else if isLoading {
                        VStack(spacing: 14) {
                            ProgressView()
                                .controlSize(.large)
                            Text("Fetching video info…")
                                .font(.headline)
                            Text(sourceURL.absoluteString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else if let errorMessage {
                        VStack(spacing: 14) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(.orange)
                            Text("Couldn't Load Video")
                                .font(.headline)
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Retry") {
                                Task { await loadMetadata() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                    } else if let metadata {
                        if metadata.items.count > 1 {
                            Picker("Clip", selection: $selectedItemIndex) {
                                ForEach(metadata.items) { item in
                                    Text("Video \(item.index + 1)").tag(item.index)
                                }
                            }
                            .pickerStyle(.segmented)
                            .disabled(isDownloading)
                            .opacity(isDownloading ? 0.6 : 1)
                            .onChange(of: selectedItemIndex) { _, _ in
                                selectDefaultVariant()
                            }
                        }

                        QualitySelectorView(
                            variants: visibleVariants,
                            selectedVariant: $selectedVariant,
                            showHandoffBadge: false
                        )
                        .disabled(isDownloading)
                        .opacity(isDownloading ? 0.6 : 1)

                        SaveVideoPrimaryButton(
                            title: selectedVariant?.kind == .audioOnly ? "Save Audio" : "Save Video",
                            isEnabled: selectedVariant != nil,
                            isDownloading: isDownloading,
                            progress: isDownloading ? progress : nil
                        ) {
                            startDownload(metadata: metadata)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(savedMedia == nil ? "Save Video" : "Saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        let completedRecord = savedMedia?.record
                        downloadTask?.cancel()
                        cleanupTempFile()
                        if let completedRecord {
                            onCompleted(completedRecord)
                        } else {
                            dismiss()
                        }
                    }
                }
            }
            .task {
                await loadMetadata()
            }
            .onDisappear {
                downloadTask?.cancel()
                cleanupTempFile()
            }
        }
    }

    private func cleanupTempFile() {
        savedMedia?.eraseFromDisk()
        savedMedia = nil
    }

    private func loadMetadata() async {
        isLoading = true
        errorMessage = nil
        do {
            let meta = try await VideoExtractionService.shared.extract(from: sourceURL)
            metadata = meta
            selectedItemIndex = 0
            selectDefaultVariant()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func selectDefaultVariant() {
        guard let item = currentItem else {
            selectedVariant = nil
            return
        }
        selectedVariant = settings.preferredQuality.selectVariant(
            from: item.variants,
            preferProgressive: false
        ) ?? item.bestVariant
    }

    private func startDownload(metadata: VideoMetadata) {
        guard let item = currentItem, let variant = selectedVariant else { return }
        cleanupTempFile()
        isDownloading = true
        errorMessage = nil
        progress = DownloadProgress(
            bytesWritten: 0,
            totalBytesExpected: variant.contentLength ?? 0,
            phase: variant.requiresMuxing ? .downloadingVideoAndAudio : .downloadingVideo
        )

        downloadTask = Task {
            do {
                let downloaded = try await SaveService.downloadToTemporaryFile(
                    metadata: metadata,
                    item: item,
                    variant: variant
                ) { prog in
                    Task { @MainActor in
                        progress = prog
                    }
                }
                isDownloading = false
                savedMedia = downloaded
            } catch ExtractionError.cancelled {
                isDownloading = false
            } catch {
                isDownloading = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
