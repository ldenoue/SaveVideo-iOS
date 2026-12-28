import Foundation
import Observation
import SaveVideoKit

@MainActor
@Observable
public final class ShareExtensionModel {
    public enum Phase: Equatable {
        case loadingURL
        case resolvingVideo(URL)
        case ready(VideoMetadata)
        case downloading
        case saved(DownloadedTempMedia)
        case failed(String)
    }

    public var phase: Phase = .loadingURL
    public var sourceURL: URL?
    public var metadata: VideoMetadata?
    public var selectedItemIndex: Int = 0
    public var selectedVariant: VideoVariant?
    public var progress: DownloadProgress = DownloadProgress(bytesWritten: 0, totalBytesExpected: 0, phase: .downloadingVideo)

    private let settings = AppSettings.shared
    private let store = SharedStore.shared
    private var activeTask: Task<Void, Never>?
    private var currentTempMedia: DownloadedTempMedia?

    public var currentItem: VideoMediaItem? {
        guard let metadata, !metadata.items.isEmpty else { return nil }
        let clamped = min(max(selectedItemIndex, 0), metadata.items.count - 1)
        return metadata.items[clamped]
    }

    public var visibleVariants: [VideoVariant] {
        guard let item = currentItem else { return [] }
        if settings.includeAudioOnlyOption {
            return item.variants
        }
        return item.variants.filter { $0.kind != .audioOnly }
    }

    public init() {}

    public func start(with extensionItems: [Any]) {
        // Sweep any orphaned temp videos left behind if iOS previously terminated the extension.
        SaveService.eraseAllTemporaryDownloads()

        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            self.phase = .loadingURL

            guard let url = await SharedURLResolver.resolveURL(from: extensionItems) else {
                self.phase = .failed(ExtractionError.noURLFound.localizedDescription)
                return
            }

            self.sourceURL = url
            self.phase = .resolvingVideo(url)
            await self.resolveMetadata(for: url)
        }
    }

    public func retry() {
        guard let sourceURL else { return }
        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            self.phase = .resolvingVideo(sourceURL)
            await self.resolveMetadata(for: sourceURL)
        }
    }

    private func resolveMetadata(for url: URL) async {
        do {
            let meta = try await VideoExtractionService.shared.extract(from: url)
            guard !Task.isCancelled else { return }
            self.metadata = meta
            self.selectedItemIndex = 0
            selectDefaultVariant(for: meta.items.first)
            self.phase = .ready(meta)
        } catch {
            guard !Task.isCancelled else { return }
            self.phase = .failed(error.localizedDescription)
        }
    }

    public func didChangeSelectedItem(to index: Int) {
        selectedItemIndex = index
        selectDefaultVariant(for: currentItem)
    }

    private func selectDefaultVariant(for item: VideoMediaItem?) {
        guard let item else {
            selectedVariant = nil
            return
        }
        selectedVariant = settings.preferredQuality.selectVariant(
            from: item.variants,
            preferProgressive: false
        ) ?? item.bestVariant
    }

    public func saveVideo() {
        guard let metadata, let item = currentItem, let variant = selectedVariant else { return }
        cleanupTempMedia()
        activeTask?.cancel()
        let initialPhase: DownloadProgress.Phase = variant.requiresMuxing
            ? .downloadingVideoAndAudio
            : .downloadingVideo
        progress = DownloadProgress(bytesWritten: 0, totalBytesExpected: variant.contentLength ?? 0, phase: initialPhase)
        phase = .downloading

        activeTask = Task { [weak self] in
            guard let model = self else { return }
            do {
                let downloaded = try await SaveService.downloadToTemporaryFile(
                    metadata: metadata,
                    item: item,
                    variant: variant,
                    store: model.store
                ) { [weak model] prog in
                    Task { @MainActor in
                        model?.progress = prog
                    }
                }
                guard !Task.isCancelled else {
                    downloaded.eraseFromDisk()
                    return
                }
                model.currentTempMedia = downloaded
                model.phase = .saved(downloaded)
            } catch ExtractionError.cancelled {
                model.phase = .ready(metadata)
            } catch {
                model.phase = .failed(error.localizedDescription)
            }
        }
    }

    public func cancelDownload() {
        activeTask?.cancel()
        cleanupTempMedia()
        if let metadata {
            phase = .ready(metadata)
        }
    }

    public func cleanupTempMedia() {
        activeTask?.cancel()
        currentTempMedia?.eraseFromDisk()
        currentTempMedia = nil
        SaveService.eraseAllTemporaryDownloads()
    }
}
