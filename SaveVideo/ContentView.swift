import SaveVideoKit
import SwiftUI
import UIKit

struct ContentView: View {
    @State private var urlInput = ""
    @State private var validationError: String?
    @State private var activeSourceURL: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    pasteCard

                    shareExtensionCard

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "trash.slash")
                            .foregroundStyle(.secondary)
                        Text("Videos are downloaded temporarily for sharing and automatically erased when you close the sheet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: Binding(
                get: { activeSourceURL != nil },
                set: { if !$0 { activeSourceURL = nil } }
            )) {
                if let url = activeSourceURL {
                    DownloadModalView(sourceURL: url) { _ in
                        urlInput = ""
                        activeSourceURL = nil
                    }
                }
            }
        }
    }

    private var pasteCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Paste a Video Link")
                .font(.headline)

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
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var shareExtensionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You can also use our Share Extension")
                .font(.headline)

            Text("Tap Share on any video in Safari or another app, then choose SaveVideo. Don't see it right away? Scroll the app row to the right, tap More, then tap Edit to add SaveVideo to Favorites so it always appears up front.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ShareMenuGuideIllustrations()
                .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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

private struct ShareMenuGuideIllustrations: View {
    var body: some View {
        VStack(spacing: 12) {
            // Visual 1: Scroll the Share Sheet row and tap "More"
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("Scroll the Share menu & tap More")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }

                VStack(spacing: 10) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: 34, height: 4)

                    HStack(spacing: 14) {
                        mockAppTile(symbol: "message.fill", color: .green, label: "Messages")
                        mockAppTile(symbol: "envelope.fill", color: .blue, label: "Mail")
                        mockAppTile(symbol: "note.text", color: .orange, label: "Notes")

                        VStack(spacing: 5) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(.tertiarySystemFill))
                                    .frame(width: 46, height: 46)
                                Image(systemName: "ellipsis")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.primary)
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(Color.accentColor, lineWidth: 2.2)
                                    .padding(-3)
                            )
                            Text("More")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .padding(12)
                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
                )
            }

            // Visual 2: Tap Edit and add SaveVideo to Favorites
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                    Text("Tap Edit, then + to pin SaveVideo")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }

                VStack(spacing: 8) {
                    HStack {
                        Text("Apps")
                            .font(.caption.weight(.bold))
                        Spacer()
                        Text("Edit")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }

                    Divider()

                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.green)

                        Image("HeroIcon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 30, height: 30)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                        Text("SaveVideo")
                            .font(.subheadline.weight(.semibold))

                        Spacer()

                        Capsule()
                            .fill(Color.green)
                            .frame(width: 36, height: 22)
                            .overlay(alignment: .trailing) {
                                Circle()
                                    .fill(.white)
                                    .frame(width: 18, height: 18)
                                    .padding(2)
                            }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .padding(12)
                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
                )
            }
        }
    }

    private func mockAppTile(symbol: String, color: Color, label: String) -> some View {
        VStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.gradient)
                    .frame(width: 46, height: 46)
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
            }
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .opacity(0.7)
    }
}
