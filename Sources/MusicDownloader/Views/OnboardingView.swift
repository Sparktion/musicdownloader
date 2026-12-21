import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var deps: Dependencies
    @AppStorage(Keys.onboardingDone) private var onboardingDone = false
    @ViewState private var showLog = true

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header

                    GroupBox("1 · Tools") {
                        VStack(alignment: .leading, spacing: 4) {
                            HomebrewRow()
                            Divider()
                            ForEach(Tool.allCases) { tool in
                                ToolRow(tool: tool)
                                if tool != Tool.allCases.last { Divider() }
                            }
                        }
                        .padding(6)
                    }

                    if let activity = deps.activity {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(activity).foregroundStyle(.secondary)
                        }
                    }

                    if !deps.log.isEmpty {
                        DisclosureGroup("Install log", isExpanded: $showLog) {
                            LogView(lines: deps.log, height: 160)
                        }
                    }

                    GroupBox("2 · Where to save music") {
                        SaveFolderRow().padding(6)
                    }
                }
                .padding(24)
            }

            Divider()
            footer.padding(16)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "music.note.house.fill")
                .font(.system(size: 40))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Music Downloader").font(.title2.bold())
                Text("Music Downloader uses yt-dlp to fetch audio and ffmpeg to convert it. Let's make sure both are installed. spotDL is optional and adds Spotify links.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Re-check") { Task { await deps.refresh() } }
                .disabled(deps.isBusy)
            Spacer()
            if deps.hasRefreshed && !deps.missing.isEmpty {
                Button("Install Missing") { Task { await deps.install(deps.missing) } }
                    .disabled(deps.brewPath == nil || deps.isBusy)
            }
            Button("Continue") { onboardingDone = true }
                .keyboardShortcut(.defaultAction)
                .disabled(!deps.requiredReady || deps.isBusy)
                .help(deps.requiredReady ? "" : "Install yt-dlp and ffmpeg first.")
        }
    }
}
