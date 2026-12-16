import AppKit
import FetchmarkCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager

    static let browsers = ["chrome", "firefox", "safari", "edge", "brave", "opera", "vivaldi", "chromium"]

    static func browserName(_ id: String) -> String {
        ["chrome": "Google Chrome", "firefox": "Firefox", "safari": "Safari", "edge": "Microsoft Edge", "brave": "Brave",
         "opera": "Opera", "vivaldi": "Vivaldi", "chromium": "Chromium"][id] ?? id
    }

    /// "500K" → "500 KB/s", "5M" → "5 MB/s".
    static func speedName(_ v: String) -> String {
        let unit = ["K": "KB/s", "M": "MB/s", "G": "GB/s"][String(v.suffix(1))] ?? "B/s"
        return String(v.dropLast()) + " " + unit
    }

    static let subtitleLanguages = ["en", "ta", "si", "hi", "ml", "te", "kn", "ar", "zh-Hans", "ja", "ko", "fr", "de", "es", "pt", "ru"]

    var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HStack {
                        Text(model.saveFolder).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        Button(model.t("settings.choose"), action: chooseFolder)
                    }
                } label: {
                    Label(model.t("settings.saveFolder"), systemImage: "folder")
                }
                Picker(selection: $model.defaultPreset) {
                    ForEach(model.presets) { Text(model.presetLabel($0.id)).tag($0.id) }
                } label: {
                    Label(model.t("settings.defaultFormat"), systemImage: "film")
                }
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $model.filenameTemplate) {
                        Label(model.t("settings.filenameTemplate"), systemImage: "textformat")
                    }
                    Text(model.t("settings.filenameHelp")).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text(model.t("settings.general"))
            }

            Section {
                Picker(selection: $model.container) {
                    ForEach(model.shared.presets.containers, id: \.self) { Text(model.t("container.\($0)")).tag($0) }
                } label: {
                    Label(model.t("home.container"), systemImage: "doc")
                }
                Picker(selection: $model.subtitles) {
                    Text(model.t("settings.subtitlesOff")).tag("off")
                    Text(model.t("settings.subtitlesEmbed")).tag("embed")
                    Text(model.t("settings.subtitlesSrt")).tag("srt")
                } label: {
                    Label(model.t("settings.subtitles"), systemImage: "captions.bubble")
                }
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $model.subtitleLanguages, prompt: Text("en,ta")) {
                        Label(model.t("settings.subtitleLanguage"), systemImage: "globe")
                    }
                    Text(model.t("settings.subtitleLanguageHelp")).font(.caption).foregroundStyle(.secondary)
                }
                .disabled(model.subtitles == "off")
                Toggle(isOn: $model.autoSubtitles) {
                    Label(model.t("home.autoSubtitles"), systemImage: "waveform")
                }
                .disabled(model.subtitles == "off")
                Picker(selection: $model.sponsorBlock) {
                    ForEach(model.shared.presets.options.sponsorBlock, id: \.self) { Text(model.t("sponsor.\($0)")).tag($0) }
                } label: {
                    Label(model.t("home.sponsorBlock"), systemImage: "forward.end")
                }
                Toggle(isOn: $model.embedExtras) {
                    Label(model.t("home.embedExtras"), systemImage: "photo.on.rectangle")
                }
            } header: {
                Text(model.t("settings.downloadOptions"))
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(selection: $model.cookiesBrowser) {
                        Text(model.t("settings.cookiesNone")).tag("")
                        ForEach(Self.browsers, id: \.self) { Text(Self.browserName($0)).tag($0) }
                    } label: {
                        Label(model.t("settings.cookies"), systemImage: "person.badge.key")
                    }
                    Text(model.t("settings.cookiesHelp")).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.cookiesBrowser == "safari" {
                        Text(model.t("settings.cookiesSafari")).font(.caption).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Picker(selection: $model.speedLimit) {
                    ForEach(model.shared.presets.options.speedLimits, id: \.self) { v in
                        Text(v.isEmpty ? model.t("settings.speedNone") : Self.speedName(v)).tag(v)
                    }
                } label: {
                    Label(model.t("settings.speedLimit"), systemImage: "speedometer")
                }
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $model.proxy, prompt: Text("socks5://127.0.0.1:1080")) {
                        Label(model.t("settings.proxy"), systemImage: "network")
                    }
                    Text(model.t("settings.proxyHelp")).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text(model.t("settings.network"))
            }

            Section {
                Picker(selection: $model.theme) {
                    Text(model.t("settings.themeSystem")).tag("system")
                    Text(model.t("settings.themeLight")).tag("light")
                    Text(model.t("settings.themeDark")).tag("dark")
                } label: {
                    Label(model.t("settings.theme"), systemImage: "circle.lefthalf.filled")
                }
                Picker(selection: $model.language) {
                    Text("English").tag("en")
                    Text("தமிழ்").tag("ta")
                } label: {
                    Label(model.t("settings.language"), systemImage: "character.bubble")
                }
            } header: {
                Text(model.t("settings.appearance"))
            }

            Section {
                engineRow("yt-dlp", installed: engine.ytdlpVersion != nil, detail: engine.ytdlpVersion)
                engineRow("ffmpeg", installed: engine.ffmpegInstalled, detail: nil)
                engineRow("Deno", installed: engine.denoInstalled, detail: nil)
                HStack {
                    switch engine.status {
                    case .working(let message, let fraction):
                        Text(message).foregroundStyle(.secondary)
                        if let fraction { ProgressView(value: fraction).frame(width: 140) } else { ProgressView().controlSize(.small) }
                    case .failed(let message):
                        Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    case .ready:
                        if let v = engine.ytdlpVersion { Text(model.t("settings.updated", ["version": v])).foregroundStyle(.secondary) }
                    case .missing:
                        EmptyView()
                    }
                    Spacer()
                    Button(engine.isReady ? model.t("settings.update") : model.t("engine.setup"), systemImage: "arrow.triangle.2.circlepath") {
                        Task { await engine.install(update: true) }
                    }
                    .disabled(engine.isWorking)
                }
            } header: {
                Text(model.t("settings.engine"))
            }

            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fetchmark").font(.headline)
                        Text(model.t("settings.version", ["version": appVersion])).foregroundStyle(.secondary)
                    }
                }
                Text(model.t("settings.aboutText")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    Label(model.t("settings.legal"), systemImage: "hand.raised").font(.headline)
                    Text(model.t("notice.text")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Link("github.com/satheez/fetchmark", destination: URL(string: "https://github.com/satheez/fetchmark")!)
                if let url = URL(string: model.shared.sites.listUrl) {
                    Link(model.t("settings.supportedSites"), destination: url)
                }
            } header: {
                Text(model.t("settings.about"))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private func engineRow(_ name: String, installed: Bool, detail: String?) -> some View {
        LabeledContent {
            Text(installed ? (detail ?? model.t("settings.installed")) : model.t("settings.notInstalled"))
                .foregroundStyle(installed ? .secondary : Color.orange)
        } label: {
            Label(name, systemImage: installed ? "checkmark.seal" : "exclamationmark.circle")
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: model.saveFolder)
        if panel.runModal() == .OK, let url = panel.url { model.saveFolder = url.path }
    }
}
