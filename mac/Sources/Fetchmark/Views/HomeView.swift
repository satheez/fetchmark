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
    @State private var choices: DownloadChoices?
    @State private var showPlaylist = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                EngineCard()
                if fetching {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(model.t("home.fetching")).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
                if let message {
                    Label(message, systemImage: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(isError ? Color.red : Color.green)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                if let info, choices != nil {
                    if info.isPlaylist { playlistCard(info) } else { videoCard(info) }
                } else if !fetching {
                    welcome
                }
                Text(model.t("notice.text"))
                    .font(.caption).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if choices == nil { choices = model.defaultChoices() }
            if let demo = model.demoInfo {
                link = demo.url ?? ""
                infoURL = link
                info = demo
                choices = model.defaultChoices()
                return
            }
            if let pending = model.pendingURL {
                model.pendingURL = nil
                link = pending
                fetch()
            } else {
                useClipboard()
            }
        }
        .onChange(of: model.demoInfo) { _, demo in
            info = demo
            link = demo?.url ?? ""
            choices = model.defaultChoices()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in useClipboard() }
        .sheet(isPresented: $showPlaylist) {
            if let info, let choices {
                PlaylistSheet(info: info) { showPlaylist = false } onDownload: { entries in
                    for e in entries {
                        var c = choices
                        c.sectionStart = ""
                        c.sectionEnd = ""
                        model.queue.add(model.request(url: e.url, choices: c, noPlaylist: true), title: e.title, thumbnail: nil)
                    }
                    showPlaylist = false
                    done()
                }
                .environmentObject(model)
            }
        }
    }

    // MARK: Parts of the page

    private var hero: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.t("home.title")).font(.system(size: 26, weight: .bold))
                    Text(model.t("app.tagline")).foregroundStyle(.white.opacity(0.88))
                }
            }
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "link").foregroundStyle(Color.secondary)
                    TextField("", text: $link, prompt: Text(model.t("home.placeholder")))
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .foregroundStyle(Color.primary)
                        .onSubmit(fetch)
                    if !link.isEmpty {
                        Button(action: clear) { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.secondary)
                            .help(model.t("home.clear"))
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))

                Button(action: paste) {
                    Label(model.t("home.paste"), systemImage: "doc.on.clipboard")
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.2)))
                }
                .buttonStyle(.plain)

                Button(action: fetch) {
                    Text(model.t("home.fetch"))
                        .fontWeight(.semibold)
                        .padding(.horizontal, 18)
                        .frame(height: 46)
                        .foregroundStyle(Brand.pink)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white))
                }
                .buttonStyle(.plain)
                .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty || fetching || !engine.isReady)
                .opacity(link.trimmingCharacters(in: .whitespaces).isEmpty || !engine.isReady ? 0.7 : 1)
            }
        }
        .foregroundStyle(.white)
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Brand.gradient))
        .shadow(color: Brand.pink.opacity(0.25), radius: 14, y: 6)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Label(model.t("home.sites"), systemImage: "globe").font(.headline)
                FlowLayout(spacing: 8) {
                    ForEach(model.shared.sites.popular, id: \.self) { site in
                        Text(site)
                            .font(.callout)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                }
                if let url = URL(string: model.shared.sites.listUrl) {
                    Link(destination: url) { Label(model.t("home.allSites"), systemImage: "arrow.up.right.square") }
                        .font(.callout)
                }
            }
            .card()

            HStack(alignment: .top, spacing: 12) {
                step(1, "doc.on.clipboard", "home.step1")
                step(2, "slider.horizontal.3", "home.step2")
                step(3, "folder", "home.step3")
            }
        }
    }

    private func step(_ n: Int, _ icon: String, _ key: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Circle().fill(Brand.gradient).frame(width: 34, height: 34)
                Image(systemName: icon).foregroundStyle(.white).font(.system(size: 15, weight: .semibold))
            }
            Text("\(n)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text(model.t(key)).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 16)
    }

    private func videoCard(_ info: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 18) {
                Thumbnail(url: info.thumbnail, seed: info.title, width: 260, duration: info.duration)
                VStack(alignment: .leading, spacing: 8) {
                    Text(info.title).font(.title2.weight(.bold)).lineLimit(3)
                    if let channel = info.channel {
                        Label(channel, systemImage: "person.crop.circle").foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        if let h = info.maxHeight { Pill(text: h >= 2160 ? "4K" : "\(h)p", systemImage: "sparkles.tv", tint: Brand.violet) }
                        if !info.subtitleLanguages.isEmpty {
                            Pill(text: "\(info.subtitleLanguages.count)", systemImage: "captions.bubble", tint: Brand.pink)
                        }
                    }
                }
            }
            ChoicesView(choices: binding, info: info, allowSection: true)
            Divider()
            footer(title: model.t("home.download"), icon: "arrow.down.circle.fill") {
                guard let choices else { return }
                let request = model.request(url: info.url ?? infoURL, choices: choices, noPlaylist: true)
                model.queue.add(request, title: info.title, thumbnail: info.thumbnail)
                done()
            }
        }
        .card(padding: 20)
    }

    private func playlistCard(_ info: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.placeholder(for: info.title))
                    Image(systemName: "list.and.film").font(.system(size: 30)).foregroundStyle(.white)
                }
                .frame(width: 120, height: 80)
                VStack(alignment: .leading, spacing: 6) {
                    Text(info.title).font(.title2.weight(.bold)).lineLimit(2)
                    if let channel = info.channel { Text(channel).foregroundStyle(.secondary) }
                    Text(model.t("home.playlistFound", ["count": "\(info.entries.count)"]))
                }
            }
            ChoicesView(choices: binding, info: info, allowSection: false)
            Divider()
            footer(title: model.t("home.choosePlaylist"), icon: "checklist") { showPlaylist = true }
                .disabled(info.entries.isEmpty)
        }
        .card(padding: 20)
    }

    private func footer(title: String, icon: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Label(model.t("home.saveTo", ["folder": (model.saveFolder as NSString).abbreviatingWithTildeInPath]), systemImage: "folder")
                .font(.callout).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(action: action) {
                Label(title, systemImage: icon).fontWeight(.semibold).padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.pink)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(sectionInvalid)
        }
    }

    private var binding: Binding<DownloadChoices> {
        Binding(get: { choices ?? model.defaultChoices() }, set: { choices = $0 })
    }

    private var sectionInvalid: Bool {
        guard let choices else { return false }
        return ArgumentBuilder.section(start: choices.sectionStart, end: choices.sectionEnd) == .invalid
    }

    // MARK: Actions

    private func clear() {
        link = ""
        info = nil
        message = nil
    }

    private func paste() {
        if let s = NSPasteboard.general.string(forType: .string) { link = s.trimmingCharacters(in: .whitespacesAndNewlines) }
        fetch()
    }

    /// Fills the box with a link from the clipboard when the box is empty.
    private func useClipboard() {
        guard link.isEmpty, info == nil, let s = NSPasteboard.general.string(forType: .string),
              let url = Links.normalize(s) else { return }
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
                var c = model.defaultChoices()
                let available = result.subtitleLanguages
                if !available.isEmpty {
                    let keep = c.subtitleLanguages.filter(available.contains)
                    c.subtitleLanguages = keep.isEmpty ? [available.contains("en") ? "en" : available[0]] : keep
                }
                let preset = model.shared.presets.preset(id: c.preset)
                if !preset.fits(maxHeight: result.maxHeight) { c.preset = "video-best" }
                choices = c
                info = result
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
        choices = model.defaultChoices()
    }
}

/// Video or audio, the quality, and the options under "More options".
struct ChoicesView: View {
    @EnvironmentObject var model: AppModel
    @Binding var choices: DownloadChoices
    let info: VideoInfo?
    let allowSection: Bool
    @State private var showOptions = false

    private var preset: Preset { model.shared.presets.preset(id: choices.preset) }

    private var tiles: [Preset] {
        let list = preset.isAudio ? model.shared.presets.audio : model.shared.presets.video
        return list.filter { $0.fits(maxHeight: info?.maxHeight) }
    }

    private var languages: [String] {
        if let info, !info.isPlaylist { return info.subtitleLanguages }
        return SettingsView.subtitleLanguages
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: Binding(get: { preset.isAudio }, set: switchKind)) {
                Label(model.t("home.kindVideo"), systemImage: "film").tag(false)
                Label(model.t("home.kindAudio"), systemImage: "music.note").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)

            Text(model.t(preset.isAudio ? "home.audioFormat" : "home.quality"))
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                let wide = tiles.filter { $0.help != nil }
                let compact = tiles.filter { $0.help == nil }
                if !wide.isEmpty { tileGrid(wide, columns: min(wide.count, 3)) }
                if !compact.isEmpty { tileGrid(compact, columns: max(compact.count, 4)) }
            }

            DisclosureGroup(isExpanded: $showOptions) {
                options.padding(.top, 10)
            } label: {
                Label(model.t("home.options"), systemImage: "slider.horizontal.3").font(.headline)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation { showOptions.toggle() } }
            }
        }
    }

    /// Tiles in rows of equal height and equal width, so every edge lines up.
    private func tileGrid(_ items: [Preset], columns: Int) -> some View {
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        return Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(rows.indices, id: \.self) { r in
                GridRow {
                    ForEach(rows[r]) { p in
                        ChoiceTile(title: model.t(p.label), note: p.help.map { model.t($0) }, selected: choices.preset == p.id) {
                            choices.preset = p.id
                            if p.isAudio && choices.subtitles == "embed" { choices.subtitles = "off" }
                        }
                        .frame(maxHeight: .infinity)
                    }
                    ForEach(0..<(columns - rows[r].count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
        }
    }

    private var options: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 14) {
            if !preset.isAudio {
                GridRow {
                    rowLabel("home.container", "doc")
                    Picker("", selection: $choices.container) {
                        ForEach(model.shared.presets.containers, id: \.self) { Text(model.t("container.\($0)")).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380)
                }
            }
            GridRow(alignment: .top) {
                rowLabel("home.subtitles", "captions.bubble")
                subtitles
            }
            if allowSection {
                GridRow(alignment: .top) {
                    rowLabel("home.section", "scissors")
                    section
                }
            }
            GridRow {
                rowLabel("home.sponsorBlock", "forward.end")
                Picker("", selection: $choices.sponsorBlock) {
                    ForEach(model.shared.presets.options.sponsorBlock, id: \.self) { Text(model.t("sponsor.\($0)")).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            GridRow {
                rowLabel("home.embedExtras", "photo.on.rectangle")
                Toggle("", isOn: $choices.embedExtras).labelsHidden().toggleStyle(.switch)
            }
        }
    }

    private func rowLabel(_ key: String, _ icon: String) -> some View {
        Label(model.t(key), systemImage: icon).frame(width: 230, alignment: .leading)
    }

    @ViewBuilder private var subtitles: some View {
        if let info, !info.isPlaylist, info.subtitleLanguages.isEmpty {
            Text(model.t("home.noSubtitles")).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Picker("", selection: $choices.subtitles) {
                    Text(model.t("settings.subtitlesOff")).tag("off")
                    if !preset.isAudio { Text(model.t("settings.subtitlesEmbed")).tag("embed") }
                    Text(model.t("settings.subtitlesSrt")).tag("srt")
                }
                .labelsHidden().fixedSize()
                if choices.subtitles != "off" {
                    Menu {
                        ForEach(languages, id: \.self) { code in
                            Toggle(LanguageNames.name(code), isOn: Binding(
                                get: { choices.subtitleLanguages.contains(code) },
                                set: { on in
                                    if on { if !choices.subtitleLanguages.contains(code) { choices.subtitleLanguages.append(code) } }
                                    else if choices.subtitleLanguages.count > 1 { choices.subtitleLanguages.removeAll { $0 == code } }
                                }))
                        }
                    } label: {
                        Label(choices.subtitleLanguages.map(LanguageNames.short).joined(separator: ", "), systemImage: "globe")
                    }
                    .fixedSize()
                    Toggle(model.t("home.autoSubtitles"), isOn: $choices.autoSubtitles).toggleStyle(.checkbox)
                }
            }
        }
    }

    private var section: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(model.t("home.sectionFrom")).foregroundStyle(.secondary)
                TextField("0:00", text: $choices.sectionStart).frame(width: 80).textFieldStyle(.roundedBorder)
                Text(model.t("home.sectionTo")).foregroundStyle(.secondary)
                TextField(Formatting.duration(info?.duration).isEmpty ? "" : Formatting.duration(info?.duration),
                          text: $choices.sectionEnd).frame(width: 80).textFieldStyle(.roundedBorder)
            }
            if ArgumentBuilder.section(start: choices.sectionStart, end: choices.sectionEnd) == .invalid {
                Text(model.t("home.sectionInvalid")).font(.caption).foregroundStyle(.red)
            } else {
                Text(model.t("home.sectionHelp")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func switchKind(_ audio: Bool) {
        guard audio != preset.isAudio else { return }
        if audio {
            choices.preset = model.shared.presets.audio.first?.id ?? choices.preset
            if choices.subtitles == "embed" { choices.subtitles = "off" }
        } else {
            let def = model.shared.presets.preset(id: model.defaultPreset)
            choices.preset = (!def.isAudio && def.fits(maxHeight: info?.maxHeight)) ? def.id : "video-best"
        }
    }
}

enum LanguageNames {
    static func name(_ code: String) -> String {
        let local = Locale.current.localizedString(forIdentifier: code)
        return local.map { "\($0) (\(code))" } ?? code
    }

    static func short(_ code: String) -> String { Locale.current.localizedString(forIdentifier: code) ?? code }
}

/// Lays out views left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing
            row = max(row, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(width, widest), height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            row = max(row, s.height)
        }
    }
}

struct PlaylistSheet: View {
    @EnvironmentObject var model: AppModel
    let info: VideoInfo
    @State private var chosen: Set<String>
    let onCancel: () -> Void
    let onDownload: ([PlaylistEntry]) -> Void

    init(info: VideoInfo, onCancel: @escaping () -> Void, onDownload: @escaping ([PlaylistEntry]) -> Void) {
        self.info = info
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
                Spacer()
                Button(model.t("common.cancel"), action: onCancel).keyboardShortcut(.cancelAction)
                Button(model.t("playlist.download", ["count": "\(chosen.count)"])) {
                    onDownload(info.entries.filter { chosen.contains($0.url) })
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(Brand.pink)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 620, height: 520)
    }
}
