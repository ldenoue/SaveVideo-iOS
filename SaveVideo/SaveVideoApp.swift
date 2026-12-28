import SaveVideoKit
import SwiftUI

@main
struct SaveVideoApp: App {
    @State private var handoffURL: URL?
    @State private var libraryRefreshToken = UUID()

    init() {
        SaveService.eraseAllTemporaryDownloads()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(refreshToken: libraryRefreshToken)
                .onOpenURL { url in
                    handleIncomingURL(url)
                }
                .sheet(isPresented: Binding(
                    get: { handoffURL != nil },
                    set: { if !$0 { handoffURL = nil; libraryRefreshToken = UUID() } }
                )) {
                    if let url = handoffURL {
                        DownloadModalView(sourceURL: url) { _ in
                            handoffURL = nil
                            libraryRefreshToken = UUID()
                        }
                    }
                }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        if let jobID = AppGroupConfig.parseHandoffJobID(from: url) {
            let store = SharedStore.shared
            if let job = store.loadPendingJobs().first(where: { $0.id == jobID }) {
                store.removeJob(id: jobID)
                handoffURL = job.sourceURL
            }
            return
        }

        if let target = AppGroupConfig.parseDownloadSourceURL(from: url) {
            handoffURL = target
            return
        }

        if URLParser.parse(url) != nil || URLParser.isShortenerURL(url) {
            handoffURL = url
        }
    }
}
