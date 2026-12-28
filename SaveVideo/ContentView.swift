import SaveVideoKit
import SwiftUI
import UIKit

struct ContentView: View {
    var refreshToken: UUID = UUID()

    @Environment(\.scenePhase) private var scenePhase

    @State private var urlInput = ""
    @State private var validationError: String?
    @State private var activeSourceURL: URL?
    @State private var savedVideos: [SavedVideoRecord] = []
    @State private var previewingRecord: SavedVideoRecord?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    pasteSectionContent
                }

                if !savedVideos.isEmpty {
                    Section {
                        ForEach(savedVideos) { record in
                            SavedVideoRow(record: record) {
                                previewingRecord = record
                            }
                        }
                        .onDelete(perform: deleteVideos)
                    } header: {
                        Text("Saved Videos")
                    }
                }

                Section {
                    shareExtensionContent
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                reloadSavedVideos()
            }
            .onChange(of: refreshToken) { _, _ in
                reloadSavedVideos()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    reloadSavedVideos()
                }
            }
            .sheet(isPresented: Binding(
                get: { activeSourceURL != nil },
                set: { if !$0 { activeSourceURL = nil; reloadSavedVideos() } }
            )) {
                if let url = activeSourceURL {
                    DownloadModalView(sourceURL: url) { _ in
                        urlInput = ""
                        activeSourceURL = nil
                        reloadSavedVideos()
                    }
                }
            }
            .sheet(item: $previewingRecord) { record in
                if let fileURL = record.localFileURL {
                    SavedRecordDetailSheet(
                        record: record,
                        fileURL: fileURL,
                        onDelete: {
                            deleteVideo(record)
                            previewingRecord = nil
                        }
                    )
                }
            }
        }
    }

    private func reloadSavedVideos() {
        let records = SharedStore.shared.loadHistory()
        savedVideos = records.filter { $0.localFileURL != nil }
    }

    private func deleteVideos(at offsets: IndexSet) {
        for index in offsets {
            let record = savedVideos[index]
            SharedStore.shared.removeHistoryRecord(id: record.id, deleteLocalFiles: true)
        }
        savedVideos.remove(atOffsets: offsets)
    }

    private func deleteVideo(_ record: SavedVideoRecord) {
        withAnimation(.easeInOut(duration: 0.2)) {
            SharedStore.shared.removeHistoryRecord(id: record.id, deleteLocalFiles: true)
            savedVideos.removeAll { $0.id == record.id }
        }
    }

    private var pasteSectionContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .foregroundStyle(.secondary)

                TextField("Paste video link…", text: $urlInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onChange(of: urlInput) { _, _ in
                        validationError = nil
                    }
                    .onSubmit {
                        submitLink()
                    }

                if urlInput.isEmpty {
                    Button("Paste") {
                        if let text = UIPasteboard.general.string {
                            urlInput = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            validationError = nil
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        urlInput = ""
                        validationError = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if let validationError {
                Text(validationError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            SaveVideoPrimaryButton(
                title: "Find Video",
                systemImage: "arrow.down.circle.fill",
                isEnabled: !urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ) {
                submitLink()
            }
        }
        .padding(.vertical, 6)
    }

    private var shareExtensionContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("You can also use our Share Extension")
                .font(.headline)

            Text("Tap Share on any video in Safari or another app, then choose SaveVideo. Don't see it right away? Scroll the app row to the right, tap More, then tap Edit to add SaveVideo to Favorites so it always appears up front.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
    }

    private func submitLink() {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLParser.extractFirstSupportedURL(from: trimmed) else {
            validationError = "Please paste a valid video link."
            return
        }
        validationError = nil
        activeSourceURL = url
    }
}

private struct SavedVideoRow: View {
    let record: SavedVideoRecord
    let onOpen: () -> Void

    private var isAudioOnly: Bool {
        record.localFileURL?.pathExtension.lowercased() == "m4a"
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                thumbnailView

                VStack(alignment: .leading, spacing: 4) {
                    Text(record.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(metaSubtitle)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var thumbnailView: some View {
        ZStack(alignment: .bottomTrailing) {
            if let thumbURL = record.localThumbnailURL,
               let uiImage = UIImage(contentsOfFile: thumbURL.path) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 76, height: 52)
                    .clipped()
            } else {
                ZStack {
                    Color(.systemFill)
                    Image(systemName: isAudioOnly ? "waveform" : "play.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 76, height: 52)
            }

            if let duration = record.formattedDuration {
                Text(duration)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(4)
            }
        }
        .frame(width: 76, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var metaSubtitle: String {
        "\(record.resolutionLabel) • \(record.formattedFileSize)"
    }
}

private struct SavedRecordDetailSheet: View {
    let record: SavedVideoRecord
    let fileURL: URL
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var media: DownloadedTempMedia {
        DownloadedTempMedia(
            fileURL: fileURL,
            tempDirectoryURL: fileURL,
            record: record,
            isAudioOnly: fileURL.pathExtension.lowercased() == "m4a"
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                SavedVideoPreviewScreen(media: media)
                    .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Delete Video")
                }
            }
        }
    }
}
