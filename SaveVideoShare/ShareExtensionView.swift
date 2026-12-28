import SaveVideoKit
import SwiftUI

public struct ShareExtensionView: View {
    @Bindable var model: ShareExtensionModel
    let onClose: () -> Void

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    switch model.phase {
                    case .loadingURL:
                        loadingView(title: "Reading shared link…", subtitle: nil)

                    case .resolvingVideo(let url):
                        loadingView(title: "Finding video…", subtitle: url.absoluteString)

                    case .ready(let metadata):
                        readyView(metadata: metadata, isDownloading: false)

                    case .downloading:
                        if let metadata = model.metadata {
                            readyView(metadata: metadata, isDownloading: true)
                        }

                    case .saved(let media):
                        SavedVideoPreviewScreen(media: media)

                    case .failed(let message):
                        failedView(message: message)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        model.cleanupTempMedia()
                        onClose()
                    }
                }
            }
        }
    }

    private var navigationTitle: String {
        if case .saved = model.phase {
            return "Saved"
        }
        return "SaveVideo"
    }

    @ViewBuilder
    private func loadingView(title: String, subtitle: String?) -> some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
            Text(title)
                .font(.headline)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    @ViewBuilder
    private func readyView(metadata: VideoMetadata, isDownloading: Bool) -> some View {
        if metadata.items.count > 1 {
            Picker("Clip", selection: Binding(
                get: { model.selectedItemIndex },
                set: { model.didChangeSelectedItem(to: $0) }
            )) {
                ForEach(metadata.items) { item in
                    Text("Video \(item.index + 1)").tag(item.index)
                }
            }
            .pickerStyle(.segmented)
            .disabled(isDownloading)
            .opacity(isDownloading ? 0.6 : 1)
        }

        QualitySelectorView(
            variants: model.visibleVariants,
            selectedVariant: $model.selectedVariant,
            showHandoffBadge: false
        )
        .disabled(isDownloading)
        .opacity(isDownloading ? 0.6 : 1)

        SaveVideoPrimaryButton(
            title: model.selectedVariant?.kind == .audioOnly ? "Save Audio" : "Save Video",
            isEnabled: model.selectedVariant != nil,
            isDownloading: isDownloading,
            progress: isDownloading ? model.progress : nil
        ) {
            model.saveVideo()
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func failedView(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.orange)

            Text("Couldn't Load Video")
                .font(.headline)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if model.sourceURL != nil {
                Button("Retry") {
                    model.retry()
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
