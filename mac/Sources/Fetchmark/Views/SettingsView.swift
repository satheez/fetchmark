import AppKit
import FetchmarkCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager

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
                    ForEach(model.presets) { Text(model.t($0.label)).tag($0.id) }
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
                Picker(selection: $model.subtitles) {
                    Text(model.t("settings.subtitlesOff")).tag("off")
                    Text(model.t("settings.subtitlesEmbed")).tag("embed")
                    Text(model.t("settings.subtitlesSrt")).tag("srt")
                } label: {
                    Label(model.t("settings.subtitles"), systemImage: "captions.bubble")
                }
                Picker(selection: $model.subtitleLanguage) {
                    ForEach(Self.subtitleLanguages, id: \.self) { Text(LanguageNames.name($0)).tag($0) }
                } label: {
                    Label(model.t("settings.subtitleLanguage"), systemImage: "globe")
                }
                .disabled(model.subtitles == "off")
            } header: {
                Text(model.t("settings.subtitles"))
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
                LabeledContent {
                    Text(model.t("settings.version", ["version": appVersion])).foregroundStyle(.secondary)
                } label: {
                    Label("Fetchmark", systemImage: "info.circle")
                }
                Text(model.t("settings.aboutText")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    Label(model.t("settings.legal"), systemImage: "hand.raised").font(.headline)
                    Text(model.t("notice.text")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Link("github.com/satheez/fetchmark", destination: URL(string: "https://github.com/satheez/fetchmark")!)
            } header: {
                Text(model.t("settings.about"))
            }
        }
        .formStyle(.grouped)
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
