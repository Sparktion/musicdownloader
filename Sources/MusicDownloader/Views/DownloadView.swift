import AppKit
import SwiftUI

struct DownloadView: View {
    @EnvironmentObject private var deps: Dependencies
    @EnvironmentObject private var queue: DownloadQueue
    @AppStorage(Keys.onboardingDone) private var onboardingDone = true
    @ViewState private var urlText = ""
    @ViewState private var notice: String?

    var body: some View {
        VStack(spacing: 0) {
            if deps.hasRefreshed && !deps.requiredReady {
                missingBanner
            }
            VStack(alignment: .leading, spacing: 14) {
                urlBar
                if let notice {
                    Text(notice).font(.caption).foregroundStyle(.red)
                }
                OptionsPanel()
                SaveFolderRow()
            }
            .padding(16)
            Divider()
            JobsList()
        }
    }

    private var urlBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").foregroundStyle(.secondary)
            TextField("Paste a link (YouTube, SoundCloud, Spotify, Bandcamp…)", text: $urlText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(start)
            Button("Paste") {
                if let text = NSPasteboard.general.string(forType: .string) {
                    urlText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            Button(action: start) {
                Label("Download", systemImage: "arrow.down.circle.fill")
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(urlText.trimmingCharacters(in: .whitespaces).isEmpty || !deps.requiredReady)
            if !deps.updates.isEmpty {
                UpdatesBadge()
            }
        }
        .controlSize(.large)
    }

    private var missingBanner: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text("yt-dlp or ffmpeg isn't installed.")
            Spacer()
            Button("Set Up") { onboardingDone = false }
        }
        .padding(10)
        .background(.orange.opacity(0.12))
    }

    private func start() {
        let result = queue.add(urlText)
        if result.added == 0 {
            notice = result.duplicates > 0 ? "That link is already in the list." : "That doesn't look like a link."
        } else {
            var skipped: [String] = []
            if result.duplicates > 0 { skipped.append("\(result.duplicates) already in the list") }
            if !result.invalid.isEmpty { skipped.append("\(result.invalid.count) that didn't look like links") }
            notice = skipped.isEmpty ? nil : "Skipped " + skipped.joined(separator: " and ") + "."
            urlText = ""
        }
    }
}

/// Small warning shown when the launch-time check found newer versions of the tools.
/// Clicking it opens Settings on the Dependencies tab.
struct UpdatesBadge: View {
    @EnvironmentObject private var deps: Dependencies
    @AppStorage(Keys.settingsTab) private var settingsTab = "general"
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button {
            settingsTab = "dependencies"
            openSettings()
        } label: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .buttonStyle(.borderless)
        .help("Updates available: " + deps.updates.keys.map(\.name).sorted().joined(separator: ", ")
              + ". Click to open Settings → Dependencies.")
        .accessibilityLabel("Updates available")
    }
}

struct OptionsPanel: View {
    @AppStorage(Keys.audioFormat) private var format = AudioFormat.mp3.rawValue
    @AppStorage(Keys.audioQuality) private var quality = AudioQuality.best.rawValue

    private let columns = [
        GridItem(.flexible(), spacing: 28, alignment: .leading),
        GridItem(.flexible(), alignment: .leading),
    ]

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 20) {
                    Picker("Format", selection: $format) {
                        ForEach(AudioFormat.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .frame(maxWidth: 260)
                    Picker("Quality", selection: $quality) {
                        ForEach(AudioQuality.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .frame(maxWidth: 220)
                    .disabled(!(AudioFormat(rawValue: format) ?? .mp3).usesQuality)
                    .help("--audio-quality. Not used for lossless or original formats.")
                }
                Divider()
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    SwitchRow(title: "Extract audio (-x)", isOn: .constant(true), enabled: false,
                              help: "-x: always on. Music Downloader only saves audio.")
                    ForEach(DownloadOption.all) { OptionToggle(option: $0) }
                }
            }
            .padding(6)
        } label: {
            Label("Options", systemImage: "slider.horizontal.3")
        }
    }
}

struct OptionToggle: View {
    let option: DownloadOption
    @AppStorage private var isOn: Bool
    @AppStorage private var requirementOn: Bool

    init(option: DownloadOption) {
        self.option = option
        _isOn = AppStorage(wrappedValue: AppDefaults.options[option.key] ?? false, option.key)
        let requirement = option.requires ?? "__always_on"
        _requirementOn = AppStorage(wrappedValue: true, requirement)
    }

    var body: some View {
        SwitchRow(title: option.title, isOn: $isOn, enabled: requirementOn, help: option.help)
    }
}

/// Label on the left, switch on the right, so switches line up in each column.
struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    var enabled = true
    var help = ""

    var body: some View {
        HStack {
            Text(title).foregroundStyle(enabled ? .primary : .secondary)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!enabled)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .help(help)
    }
}

struct JobsList: View {
    @EnvironmentObject private var queue: DownloadQueue

    var body: some View {
        if queue.jobs.isEmpty {
            ContentUnavailableView(
                "No downloads yet",
                systemImage: "music.note.list",
                description: Text("Paste a link above and press Download. You can paste several links at once.")
            )
            .frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text("Downloads").font(.headline)
                    Spacer()
                    Button("Clear Finished") { queue.clearFinished() }
                        .disabled(!queue.jobs.contains { !$0.isActive })
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                List {
                    ForEach(queue.jobs.reversed()) { job in
                        JobRow(job: job)
                    }
                }
                .listStyle(.inset)
            }
        }
    }
}

struct JobRow: View {
    @EnvironmentObject private var queue: DownloadQueue
    @EnvironmentObject private var deps: Dependencies
    @ObservedObject var job: DownloadJob
    @ViewState private var showLog = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                statusIcon.frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.title ?? job.url)
                        .font(.body.weight(.medium))
                        .lineLimit(1).truncationMode(.tail)
                    if job.title != nil {
                        Text(job.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if case .failed(let message) = job.status {
                        Text(message).font(.caption).foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    } else if !job.detail.isEmpty {
                        Text(job.detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    if case .partial(let message) = job.status {
                        Text(message).font(.caption).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                Spacer()
                buttons
            }
            if job.status == .running || job.status == .converting {
                if job.status == .converting {
                    ProgressView().progressViewStyle(.linear)
                } else {
                    ProgressView(value: job.progress)
                }
            }
            if showLog {
                LogView(lines: job.log, height: 120)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var statusIcon: some View {
        switch job.status {
        case .queued: Image(systemName: "clock").foregroundStyle(.secondary)
        case .running, .converting: Image(systemName: "arrow.down.circle").foregroundStyle(.tint)
        case .finished: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .skipped: Image(systemName: "forward.end.circle").foregroundStyle(.secondary)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .partial: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .cancelled: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 6) {
            if job.status == .finished || job.isPartial || job.status == .cancelled, let file = job.files.last {
                Button("Show in Finder") { FileHelpers.reveal(file) }
            }
            if job.isFailed && job.isSpotify && deps.paths[.spotdl] == nil {
                Button("Install spotDL") {
                    Task {
                        await deps.install([.spotdl])
                        if deps.paths[.spotdl] != nil { queue.retry(job) }
                    }
                }
                .disabled(deps.isBusy || deps.waitingForHomebrew)
                if let activity = deps.activity {
                    ProgressView().controlSize(.small).help(activity)
                }
            } else if job.isFailed {
                Button("Retry") { queue.retry(job) }
            }
            if job.isPartial {
                Button("Retry") { queue.retry(job) }
            }
            if job.status == .cancelled {
                Button("Retry") { queue.retry(job) }
            }
            if job.isActive {
                Button("Cancel") { queue.cancel(job) }
            }
            Button { showLog.toggle() } label: { Image(systemName: "text.alignleft") }
                .help(showLog ? "Hide log" : "Show log")
            if !job.isActive {
                Button { queue.remove(job) } label: { Image(systemName: "xmark") }
                    .help("Remove from list")
            }
        }
        .buttonStyle(.borderless)
    }
}
