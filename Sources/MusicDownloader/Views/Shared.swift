import AppKit
import SwiftUI

/// One row in the dependency checklist (onboarding and Settings).
struct ToolRow: View {
    @EnvironmentObject private var deps: Dependencies
    let tool: Tool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if deps.hasRefreshed {
                StatusIcon(ok: deps.paths[tool] != nil, optional: !tool.isRequired)
            } else {
                ProgressView().controlSize(.small).frame(width: 26)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tool.name).font(.headline)
                    if let badge = tool.badge {
                        Text(badge)
                            .font(.caption2)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(tool.summary).font(.caption).foregroundStyle(.secondary)
                if !deps.hasRefreshed {
                    Text("Checking…").font(.caption).foregroundStyle(.secondary)
                } else if let version = deps.versions[tool] {
                    HStack(spacing: 4) {
                        Text("Installed: \(version)").font(.caption).monospacedDigit()
                        if let latest = deps.updates[tool] {
                            Text("→ \(latest) available").font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }
            Spacer()
            if !deps.hasRefreshed {
                EmptyView()
            } else if deps.paths[tool] == nil {
                Button("Install") { Task { await deps.install([tool]) } }
                    .disabled(deps.isBusy || deps.waitingForHomebrew)
            } else if deps.updates[tool] != nil {
                Button("Update") { Task { await deps.update([tool]) } }
                    .disabled(deps.isBusy)
            }
        }
        .padding(.vertical, 4)
    }
}

struct StatusIcon: View {
    let ok: Bool
    var optional = false

    var body: some View {
        Image(systemName: ok ? "checkmark.circle.fill" : (optional ? "exclamationmark.circle.fill" : "xmark.circle.fill"))
            .font(.title2)
            .foregroundStyle(ok ? .green : (optional ? .orange : .red))
            .frame(width: 26)
    }
}

/// Homebrew status with instructions when it's missing.
struct HomebrewRow: View {
    @EnvironmentObject private var deps: Dependencies
    @ViewState private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StatusIcon(ok: deps.brewPath != nil)
            VStack(alignment: .leading, spacing: 4) {
                Text("Homebrew").font(.headline)
                if let path = deps.brewPath {
                    Text("Found at \(path). Used to install and update the tools below.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if deps.waitingForHomebrew {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Installing in Terminal. Follow the steps there; Music Downloader carries on by itself when it's done.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Cancel") { deps.stopWaitingForHomebrew() }
                        .controlSize(.small)
                } else {
                    Text("Homebrew installs and updates the tools. Install Homebrew opens Terminal and runs Homebrew's official installer, which asks for your Mac password.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Install Homebrew") { deps.installHomebrew() }
                        .buttonStyle(.borderedProminent)
                        .padding(.vertical, 2)
                    Text("Or paste this into Terminal yourself:")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text(Dependencies.homebrewInstallCommand)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .lineLimit(2)
                        Button(copied ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Dependencies.homebrewInstallCommand, forType: .string)
                            copied = true
                        }
                        Link("brew.sh", destination: URL(string: "https://brew.sh")!)
                    }
                }
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }
}

/// Scrolling monospaced log that follows new output.
struct LogView: View {
    let lines: [String]
    var height: CGFloat = 140

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                }
                .padding(8)
            }
            .frame(height: height)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            .onChange(of: lines.count) { _, count in
                proxy.scrollTo(count - 1, anchor: .bottom)
            }
            .onAppear { proxy.scrollTo(lines.count - 1, anchor: .bottom) }
        }
    }
}

/// Save-folder display with Change and Reveal buttons.
struct SaveFolderRow: View {
    @AppStorage(Keys.saveFolder) private var saveFolder = AppDefaults.defaultFolder

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(FileHelpers.displayPath(saveFolder))
                .lineLimit(1).truncationMode(.middle)
                .help(saveFolder)
            Spacer()
            Button("Change…") {
                if let folder = FileHelpers.chooseFolder(startingAt: saveFolder) { saveFolder = folder }
            }
            Button {
                try? FileManager.default.createDirectory(atPath: saveFolder, withIntermediateDirectories: true)
                FileHelpers.reveal(saveFolder)
            } label: {
                Image(systemName: "arrow.up.forward.app")
            }
            .help("Open in Finder")
        }
    }
}

/// The macOS 27 SDK resolves `@State` to a macro whose plugin only ships with full Xcode.
/// Going through a typealias uses the plain property wrapper, so the app builds with
/// just the Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>
