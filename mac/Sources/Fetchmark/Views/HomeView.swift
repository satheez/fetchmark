import AppKit
import FetchmarkCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager

    @State private var link = ""
    @State private var info: VideoInfo?
    @State private var infoURL = ""
    @State private var fetching = false
    @State private var message: String?
    @State private var isError = false
    @State private var preset = ""
    @State private var subtitles = "off"
    @State private var subtitleLanguage = "en"
    @State private var showPlaylist = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.t("home.title")).font(.largeTitle.weight(.semibold))
                    Text(model.t("app.tagline")).foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    TextField(model.t("home.placeholder"), text: $link)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .onSubmit(fetch)
                    Button(model.t("home.paste"), systemImage: "doc.on.clipboard", action: paste)
                        .controlSize(.large)
                    Button(model.t("home.fetch"), action: fetch)
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                        .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty || fetching || !engine.isReady)
                }

                EngineCard()

                if fetching {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(model.t("home.fetching")).foregroundStyle(.secondary)
                    }
                }
                if let message {
                    Label(message, systemImage: isError ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(isError ? Color.red : Color.green)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let info {
                    if info.isPlaylist { playlistCard(info) } else { videoCard(info) }
                }
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .onAppear {
            if preset.isEmpty { resetChoices() }
            if let pending = model.pendingURL {
                model.pendingURL = nil
                link = pending
                fetch()
            } else {
                useClipboard()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in useClipboard() }
        .sheet(isPresented: $showPlaylist) {
            if let info {
                PlaylistSheet(info: info, preset: preset) { showPlaylist = false } onDownload: { entries, chosen in
                    for e in entries {
                        model.queue.add(model.request(url: e.url, preset: chosen, noPlaylist: true), title: e.title, thumbnail: nil)
                    }
                    showPlaylist = false
                    done()
                }
                .environmentObject(model)
            }
        }
    }

    private func videoCard(_ info: VideoInfo) -> some View {
        HStack(alignment: .top, spacing: 18) {
            Thumbnail(url: info.thumbnail, width: 240)
            VStack(alignment: .leading, spacing: 10) {
                Text(info.title).font(.title3.weight(.semibold)).lineLimit(3)
                HStack(spacing: 14) {
                    if let channel = info.channel { Label(channel, systemImage: "person.crop.circle") }
                    if info.duration != nil { Label(Formatting.duration(info.duration), systemImage: "clock") }
                }
                .foregroundStyle(.secondary)

                Picker(model.t("home.format"), selection: $preset) {
                    ForEach(model.presets) { Text(model.t($0.label)).tag($0.id) }
                }
                .frame(maxWidth: 360)

                Picker(model.t("home.subtitles"), selection: $subtitles) {
                    Text(model.t("settings.subtitlesOff")).tag("off")
                    if !model.shared.presets.preset(id: preset).isAudio {
                        Text(model.t("settings.subtitlesEmbed")).tag("embed")
                    }
                    Text(model.t("settings.subtitlesSrt")).tag("srt")
                }
                .frame(maxWidth: 360)
                .disabled(info.subtitleLanguages.isEmpty)

                if subtitles != "off" && !info.subtitleLanguages.isEmpty {
                    Picker(model.t("settings.subtitleLanguage"), selection: $subtitleLanguage) {
                        ForEach(info.subtitleLanguages, id: \.self) { Text(LanguageNames.name($0)).tag($0) }
                    }
                    .frame(maxWidth: 360)
                }

                Button(model.t("home.download"), systemImage: "arrow.down.circle.fill") {
                    let request = model.request(url: info.url ?? infoURL, preset: preset,
                                                subtitles: info.subtitleLanguages.isEmpty ? "off" : subtitles,
                                                subtitleLanguage: subtitleLanguage, noPlaylist: true)
                    model.queue.add(request, title: info.title, thumbnail: info.thumbnail)
                    done()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.4)))
        .onChange(of: preset) { _, new in
            if model.shared.presets.preset(id: new).isAudio && subtitles == "embed" { subtitles = "off" }
        }
    }

    private func playlistCard(_ info: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(info.title, systemImage: "list.and.film").font(.title3.weight(.semibold))
            if let channel = info.channel { Text(channel).foregroundStyle(.secondary) }
            Text(model.t("home.playlistFound", ["count": "\(info.entries.count)"]))
            Button(model.t("home.choosePlaylist"), systemImage: "checklist") { showPlaylist = true }
                .buttonStyle(.borderedProminent)
                .disabled(info.entries.isEmpty)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.4)))
    }

    private func resetChoices() {
        preset = model.defaultPreset
        subtitles = model.subtitles
        subtitleLanguage = model.subtitleLanguage
    }

    private func paste() {
        if let s = NSPasteboard.general.string(forType: .string) { link = s.trimmingCharacters(in: .whitespacesAndNewlines) }
        fetch()
    }

    /// Fills the box with a video link from the clipboard when the box is empty.
    private func useClipboard() {
        guard link.isEmpty, info == nil, let s = NSPasteboard.general.string(forType: .string),
              let url = Links.normalize(s), url.range(of: "youtu", options: .caseInsensitive) != nil else { return }
        link = url
        message = model.t("home.clipboardFound")
        isError = false
    }

    private func fetch() {
        guard let url = Links.normalize(link) else {
            message = model.t("home.invalidUrl")
            isError = true
            info = nil
            return
        }
        link = url
        fetching = true
        message = nil
        info = nil
        Task {
            do {
                let result = try await model.fetchInfo(url)
                infoURL = url
                info = result
                resetChoices()
                if let first = result.subtitleLanguages.first, !result.subtitleLanguages.contains(subtitleLanguage) {
                    subtitleLanguage = result.subtitleLanguages.contains("en") ? "en" : first
                }
            } catch {
                message = error.localizedDescription
                isError = true
            }
            fetching = false
        }
    }

    private func done() {
        message = model.t("home.added")
        isError = false
        info = nil
        link = ""
    }
}

enum LanguageNames {
    static func name(_ code: String) -> String {
        let local = Locale.current.localizedString(forIdentifier: code)
        return local.map { "\($0) (\(code))" } ?? code
    }
}

struct PlaylistSheet: View {
    @EnvironmentObject var model: AppModel
    let info: VideoInfo
    @State var preset: String
    @State private var chosen: Set<String>
    let onCancel: () -> Void
    let onDownload: ([PlaylistEntry], String) -> Void

    init(info: VideoInfo, preset: String, onCancel: @escaping () -> Void, onDownload: @escaping ([PlaylistEntry], String) -> Void) {
        self.info = info
        _preset = State(initialValue: preset)
        _chosen = State(initialValue: Set(info.entries.map(\.url)))
        self.onCancel = onCancel
        self.onDownload = onDownload
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.t("playlist.title")).font(.title2.weight(.semibold))
            Text(info.title).foregroundStyle(.secondary)
            HStack {
                Button(model.t("playlist.selectAll")) { chosen = Set(info.entries.map(\.url)) }
                Button(model.t("playlist.selectNone")) { chosen = [] }
                Spacer()
                Text(model.t("playlist.selected", ["count": "\(chosen.count)"])).foregroundStyle(.secondary)
            }
            List(info.entries) { entry in
                Toggle(isOn: Binding(get: { chosen.contains(entry.url) },
                                     set: { if $0 { chosen.insert(entry.url) } else { chosen.remove(entry.url) } })) {
                    HStack {
                        Text(entry.title).lineLimit(1)
                        Spacer()
                        Text(Formatting.duration(entry.duration)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .toggleStyle(.checkbox)
            }
            .frame(minHeight: 280)
            HStack {
                Picker(model.t("home.format"), selection: $preset) {
                    ForEach(model.presets) { Text(model.t($0.label)).tag($0.id) }
                }
                .frame(maxWidth: 320)
                Spacer()
                Button(model.t("common.cancel"), action: onCancel).keyboardShortcut(.cancelAction)
                Button(model.t("playlist.download", ["count": "\(chosen.count)"])) {
                    onDownload(info.entries.filter { chosen.contains($0.url) }, preset)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 620, height: 520)
    }
}
