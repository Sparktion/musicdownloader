import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched with `swift run` (no .app bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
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
        _queue = StateObject(wrappedValue: DownloadQueue(deps: deps))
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
        .task { await deps.refresh() }
        .onAppear { (Theme(rawValue: theme) ?? .system).apply() }
        .onChange(of: theme) { _, value in (Theme(rawValue: value) ?? .system).apply() }
    }
}
