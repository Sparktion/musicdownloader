import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the app so quitting can check for running downloads.
    static weak var queue: DownloadQueue?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched with `swift run` (no .app bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing the window quits, unless downloads are running; then they finish in the
    /// background and clicking the Dock icon brings the window back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(Self.queue?.hasActiveJobs ?? false)
    }

    /// Without this, quitting mid-download left yt-dlp/spotDL running with no app.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let queue = Self.queue, queue.hasActiveJobs else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Downloads are still running"
        alert.informativeText = "Quitting stops them. Tracks that already finished are kept."
        alert.addButton(withTitle: "Keep Downloading")
        alert.addButton(withTitle: "Quit")
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        queue.cancelAll()
        // Let cancelled jobs tidy up first: Spotify downloads move their finished tracks into
        // the save folder after spotDL stops.
        Task { @MainActor in
            await queue.waitUntilIdle(timeout: 15)
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct MusicDownloaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var deps: Dependencies
    @StateObject private var queue: DownloadQueue

    init() {
        AppDefaults.register()
        AppDefaults.cleanTempFolder()
        let deps = Dependencies()
        _deps = StateObject(wrappedValue: deps)
        let queue = DownloadQueue(deps: deps)
        AppDelegate.queue = queue
        _queue = StateObject(wrappedValue: queue)
    }

    var body: some Scene {
        Window("Music Downloader", id: "main") {
            RootView()
                .environmentObject(deps)
                .environmentObject(queue)
        }
        .defaultSize(width: 680, height: 720)

        Settings {
            SettingsView()
                .environmentObject(deps)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var deps: Dependencies
    @AppStorage(Keys.onboardingDone) private var onboardingDone = false
    @AppStorage(Keys.theme) private var theme = Theme.system.rawValue

    var body: some View {
        Group {
            if onboardingDone {
                DownloadView()
            } else {
                OnboardingView()
            }
        }
        .frame(minWidth: 600, minHeight: 620)
        .task {
            await deps.refresh()
            // Once per launch, quietly look for newer yt-dlp, ffmpeg, deno, spotDL and Homebrew.
            deps.checkForUpdatesInBackground()
        }
        .onAppear { (Theme(rawValue: theme) ?? .system).apply() }
        .onChange(of: theme) { _, value in (Theme(rawValue: value) ?? .system).apply() }
    }
}
