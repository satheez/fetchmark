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
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader(title: model.t("nav.settings")) { EmptyView() }
                general
                downloads
                network
                engineSection
                about
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
            .pageWidth()
        }
    }

    private var general: some View {
        SettingsSection(title: model.t("settings.general")) {
            SettingRow(title: model.t("settings.saveFolder")) {
                HStack(spacing: 10) {
                    Text((model.saveFolder as NSString).abbreviatingWithTildeInPath).foregroundStyle(Brand.quietText).lineLimit(1).truncationMode(.middle)
                    Button(model.t("settings.choose"), action: chooseFolder).buttonStyle(PlainButton()).fixedSize()
                }
            }
            SettingRow(title: model.t("settings.defaultFormat")) {
                pick("settings.defaultFormat", model.presets.map { DropdownItem(value: $0.id, title: model.presetLabel($0.id)) }, $model.defaultPreset)
            }
            SettingRow(title: model.t("settings.filenameTemplate"), help: model.t("settings.filenameHelp")) {
                OutlinedField(prompt: "%(title)s.%(ext)s", text: $model.filenameTemplate, label: model.t("settings.filenameTemplate")).frame(width: Self.controlWidth)
            }
            SettingRow(title: model.t("settings.language"), last: true) {
                pick("settings.language", [DropdownItem(value: "en", title: "English"), DropdownItem(value: "ta", title: "தமிழ்")], $model.language)
            }
        }
    }

    private var downloads: some View {
        SettingsSection(title: model.t("settings.downloadOptions")) {
            SettingRow(title: model.t("home.container")) {
                pick("home.container", model.shared.presets.containers.map { DropdownItem(value: $0, title: model.t("container.\($0)")) }, $model.container)
            }
            SettingRow(title: model.t("settings.subtitles")) {
                pick("settings.subtitles", [DropdownItem(value: "off", title: model.t("settings.subtitlesOff")),
                                            DropdownItem(value: "embed", title: model.t("settings.subtitlesEmbed")),
                                            DropdownItem(value: "srt", title: model.t("settings.subtitlesSrt"))], $model.subtitles)
            }
            SettingRow(title: model.t("settings.subtitleLanguage"), help: model.t("settings.subtitleLanguageHelp")) {
                OutlinedField(prompt: "en,ta", text: $model.subtitleLanguages, label: model.t("settings.subtitleLanguage")).frame(width: Self.controlWidth)
            }
            .disabled(model.subtitles == "off")
            .opacity(model.subtitles == "off" ? 0.5 : 1)
            SettingRow(title: model.t("home.autoSubtitles")) { toggle("home.autoSubtitles", $model.autoSubtitles) }
                .disabled(model.subtitles == "off")
                .opacity(model.subtitles == "off" ? 0.5 : 1)
            SettingRow(title: model.t("home.sponsorBlock")) {
                pick("home.sponsorBlock", model.shared.presets.options.sponsorBlock.map { DropdownItem(value: $0, title: model.t("sponsor.\($0)")) }, $model.sponsorBlock)
            }
            SettingRow(title: model.t("home.embedExtras"), last: true) { toggle("home.embedExtras", $model.embedExtras) }
        }
    }

    private var network: some View {
        SettingsSection(title: model.t("settings.network")) {
            SettingRow(title: model.t("settings.cookies"), help: model.t("settings.cookiesHelp"),
                       warning: model.cookiesBrowser == "safari" ? model.t("settings.cookiesSafari") : nil) {
                pick("settings.cookies", browserItems, $model.cookiesBrowser)
            }
            SettingRow(title: model.t("settings.speedLimit")) {
                pick("settings.speedLimit", model.shared.presets.options.speedLimits.map {
                    DropdownItem(value: $0, title: $0.isEmpty ? model.t("settings.speedNone") : Self.speedName($0))
                }, $model.speedLimit)
            }
            SettingRow(title: model.t("settings.proxy"), help: model.t("settings.proxyHelp"), last: true) {
                OutlinedField(prompt: "socks5://127.0.0.1:1080", text: $model.proxy, label: model.t("settings.proxy")).frame(width: Self.controlWidth)
            }
        }
    }

    private var engineSection: some View {
        SettingsSection(title: model.t("settings.engine")) {
            engineRow("yt-dlp", installed: engine.ytdlpVersion != nil, detail: engine.ytdlpVersion)
            engineRow("FFmpeg", installed: engine.ffmpegInstalled, detail: nil)
            engineRow("Deno", installed: engine.denoInstalled, detail: nil)
            HStack(spacing: 14) {
                switch engine.status {
                case .working(let message, let fraction):
                    Text(message).foregroundStyle(Brand.quietText).lineLimit(1)
                    ProgressBar(fraction: fraction).frame(width: 140)
                case .failed(let message):
                    Text(message).foregroundStyle(Brand.danger).fixedSize(horizontal: false, vertical: true)
                case .ready:
                    if let v = engine.ytdlpVersion { Text(model.t("settings.updated", ["version": v])).foregroundStyle(Brand.quietText) }
                case .missing:
                    EmptyView()
                }
                Spacer(minLength: 0)
                Button(engine.isReady ? model.t("settings.update") : model.t("engine.setup")) {
                    Task { await engine.install(update: true) }
                }
                .buttonStyle(PlainButton())
                .disabled(engine.isWorking)
            }
            .font(.system(size: 14))
            .padding(.vertical, 12)
        }
    }

    private var about: some View {
        SettingsSection(title: model.t("settings.about")) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.t("app.name")).font(.system(size: 15, weight: .semibold))
                        Text(model.t("settings.version", ["version": appVersion])).foregroundStyle(Brand.quietText)
                    }
                }
                Text(model.t("settings.aboutText")).foregroundStyle(Brand.quietText).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.t("settings.legal")).fontWeight(.semibold)
                    Text(model.t("notice.text")).foregroundStyle(Brand.quietText).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 20) {
                    Link(destination: URL(string: "https://github.com/satheez/fetchmark")!) { Text("github.com/satheez/fetchmark").underline() }
                    if let url = URL(string: model.shared.sites.listUrl) {
                        Link(destination: url) { Text(model.t("settings.supportedSites")).underline() }
                    }
                }
                .foregroundStyle(Brand.primary)
            }
            .font(.system(size: 14))
            .foregroundStyle(Brand.text)
            .padding(.vertical, 18)
        }
    }

    private var browserItems: [DropdownItem<String>] {
        let none = DropdownItem(value: "", title: model.t("settings.cookiesNone"))
        return [none] + Self.browsers.map { DropdownItem(value: $0, title: Self.browserName($0)) }
    }

    private static let controlWidth: CGFloat = 280

    private func pick(_ key: String, _ items: [DropdownItem<String>], _ selection: Binding<String>) -> some View {
        Dropdown(items: items, selection: selection, label: model.t(key)).frame(width: Self.controlWidth)
    }

    private func toggle(_ key: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(model.t(key), isOn: isOn).labelsHidden().toggleStyle(.switch).tint(Brand.primary)
    }

    private func engineRow(_ name: String, installed: Bool, detail: String?) -> some View {
        SettingRow(title: name) {
            Text(installed ? (detail ?? model.t("settings.installed")) : model.t("settings.notInstalled"))
                .foregroundStyle(installed ? Brand.quietText : Brand.danger)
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

/// A heading and a card of settings.
struct SettingsSection<Rows: View>: View {
    let title: String
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(text: title)
            VStack(spacing: 0) { rows() }
                .padding(.horizontal, 20)
                .card(padding: 0)
        }
    }
}

/// One setting: its name, a line of help if it needs one, and its control on the right.
struct SettingRow<Control: View>: View {
    let title: String
    var help: String?
    var warning: String?
    var last = false
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14)).foregroundStyle(Brand.text)
                if let help { Text(help).font(.system(size: 12)).foregroundStyle(Brand.quietText) }
                if let warning { Text(warning).font(.system(size: 12)).foregroundStyle(Brand.danger) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            control().font(.system(size: 14))
        }
        .padding(.vertical, 9)
        .frame(minHeight: 54)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Brand.rule).frame(height: 1) } }
    }
}
