import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var deps: Dependencies
    @AppStorage(Keys.settingsTab) private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag("general")
            DependencySettings()
                .tabItem {
                    Label(deps.updates.isEmpty ? "Dependencies" : "Updates Available",
                          systemImage: deps.updates.isEmpty ? "shippingbox" : "exclamationmark.triangle")
                }
                .tag("dependencies")
            AdvancedSettings()
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
                .tag("advanced")
        }
        .frame(width: 560)
        .padding(20)
    }
}

struct GeneralSettings: View {
    @AppStorage(Keys.theme) private var theme = Theme.system.rawValue

    var body: some View {
        Form {
            Section("Save downloads to") {
                SaveFolderRow()
            }
            Section("Appearance") {
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }
        }
        .formStyle(.grouped)
        .frame(height: 260)
    }
}

struct DependencySettings: View {
    @EnvironmentObject private var deps: Dependencies
    @AppStorage(Keys.onboardingDone) private var onboardingDone = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox {
                VStack(alignment: .leading, spacing: 4) {
                    HomebrewRow()
                    ForEach(Tool.allCases) { tool in
                        Divider()
                        ToolRow(tool: tool)
                    }
                }
                .padding(6)
            }

            HStack {
                Button("Check for Updates") { Task { await deps.checkForUpdates() } }
                Button("Update All") { Task { await deps.updateAll() } }
                    .buttonStyle(.borderedProminent)
                Spacer()
                if let activity = deps.activity {
                    ProgressView().controlSize(.small)
                    Text(activity).font(.caption).foregroundStyle(.secondary)
                } else if let checked = deps.lastChecked {
                    Text("Checked \(checked.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(deps.isBusy || deps.waitingForHomebrew)

            LogView(lines: deps.log.isEmpty ? ["Install and update output appears here."] : deps.log, height: 150)

            HStack {
                Button("Re-check") { Task { await deps.refresh() } }
                    .disabled(deps.isBusy)
                Spacer()
                Button("Run Setup Again") { onboardingDone = false }
            }
        }
        .task { if !deps.hasRefreshed { await deps.refresh() } }
    }
}

struct AdvancedSettings: View {
    @AppStorage(Keys.filenameTemplate) private var template = AppDefaults.filenameTemplate
    @AppStorage(Keys.cookiesBrowser) private var cookies = CookieBrowser.none.rawValue
    @ViewState private var confirmClearArchive = false
    @ViewState private var archiveMessage: String?

    var body: some View {
        Form {
            Section {
                TextField("File name", text: $template)
                    .font(.body.monospaced())
                HStack {
                    Text("yt-dlp output template. Spotify links are named \"Artist - Title\".")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset") { template = AppDefaults.filenameTemplate }
                    Link("Fields", destination: URL(string: "https://github.com/yt-dlp/yt-dlp#output-template")!)
                }
            } header: {
                Text("File names")
            }

            Section {
                Picker("Use cookies from", selection: $cookies) {
                    ForEach(CookieBrowser.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Text("--cookies-from-browser: lets yt-dlp use your browser sign-in for age-restricted or members-only audio. The browser may ask for permission.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Sign-in")
            }

            Section {
                HStack {
                    Button("Reset Download Options") { AppDefaults.resetDownloadOptions() }
                    Button("Clear Download History…") { confirmClearArchive = true }
                    Spacer()
                    if let archiveMessage { Text(archiveMessage).font(.caption).foregroundStyle(.secondary) }
                }
                Text("Download history is what \"Skip already downloaded\" uses. Clearing it lets you download the same tracks again.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Reset")
            }
        }
        .formStyle(.grouped)
        .frame(height: 470)
        .confirmationDialog("Clear download history?", isPresented: $confirmClearArchive) {
            Button("Clear History", role: .destructive) {
                AppDefaults.clearDownloadHistory()
                archiveMessage = "History cleared"
            }
        } message: {
            Text("Your downloaded files are not touched. Previously downloaded tracks will no longer be skipped.")
        }
    }
}
