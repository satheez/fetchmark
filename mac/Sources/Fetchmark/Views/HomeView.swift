import AppKit
import FetchmarkCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager
    @EnvironmentObject var icons: SiteIcons

    /// The page's state lives in the app, so it's still here when you come back from another page.
    @ObservedObject private var session = AppModel.shared.home
    @State private var showPlaylist = false
    @FocusState private var linkFocused: Bool

    private var link: String { get { session.link } nonmutating set { session.link = newValue } }
    private var info: VideoInfo? { get { session.info } nonmutating set { session.info = newValue } }
    private var infoURL: String { get { session.infoURL } nonmutating set { session.infoURL = newValue } }
    private var fetching: Bool { get { session.fetching } nonmutating set { session.fetching = newValue } }
    private var message: String? { session.message }
    private var isError: Bool { session.isError }
    private var choices: DownloadChoices? { get { session.choices } nonmutating set { session.choices = newValue } }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PageHeader(title: model.t("nav.download")) { EmptyView() }
                    linkBar
                    EngineCard()
                    if let message {
                        Label(message, systemImage: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(isError ? Brand.danger : Brand.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if fetching {
                        FetchingCard(host: FetchingCard.host(of: link), site: icons.icon(for: link), text: model.t("home.fetching"), here: model.t("home.thisMac"))
                    } else if let info, choices != nil {
                        details(info)
                    } else {
                        welcome
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
                .pageWidth()
            }
            // The button stays in view while the choices scroll.
            if let info, choices != nil, !fetching { footer(info) }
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
            } else if info == nil && !fetching {
                useClipboard()
            }
        }
        .onChange(of: model.demoFetching) { _, on in
            fetching = on
            if on { info = nil; link = ScreenshotTour.demoVideo.url ?? "" }
        }
        .onChange(of: model.demoInfo) { _, demo in
            info = demo
            link = demo?.url ?? ""
            infoURL = link
            choices = model.defaultChoices()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in useClipboard() }
        .sheet(isPresented: $showPlaylist) {
            if let info, let choices {
                PlaylistSheet(info: info) { showPlaylist = false } onDownload: { entries in
                    showPlaylist = false
                    // A question can't open while the sheet is still closing.
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        session.download(entries, choices)
                    }
                }
                .environmentObject(model)
            }
        }
        .alert(questionTitle, isPresented: Binding(get: { session.question != nil }, set: { if !$0 { session.question = nil } }),
               presenting: session.question) { question in
            switch question.found {
            case .queued:
                Button(model.t("duplicate.showDownloads")) { model.page = .downloads }
            case .saved:
                Button(model.t("downloads.replace")) { session.answer(question, .replace) }
                Button(model.t("downloads.keepBoth")) { session.answer(question, .keepBoth) }
            case .several:
                Button(model.t("duplicate.skip")) { session.answer(question, .skip) }
                Button(model.t("downloads.replace")) { session.answer(question, .replace) }
            }
            Button(model.t("common.cancel"), role: .cancel) {}
        } message: { question in
            switch question.found {
            case .queued: Text(model.t("duplicate.queuedText"))
            case .saved(let entry): Text(model.savedText(entry))
            case .several(let count): Text(model.t("duplicate.listText", ["count": "\(count)", "total": "\(question.wanted.count)"]))
            }
        }
    }

    private var questionTitle: String {
        switch session.question?.found {
        case .queued: return model.t("duplicate.queuedTitle")
        case .several: return model.t("duplicate.listTitle")
        default: return model.t("duplicate.title")
        }
    }

    // MARK: Parts of the page

    private var linkText: String { link.trimmingCharacters(in: .whitespaces) }
    /// The link in the box is the one shown below, so there is nothing to look up.
    private var isShown: Bool { info != nil && !fetching && linkText == infoURL }

    /// The box for the link. One of its buttons is burgundy: Paste while it's empty, then Get info.
    private var linkBar: some View {
        HStack(spacing: 8) {
            SiteIcon(url: link, size: 18) {
                Image(systemName: "link").font(.system(size: 14, weight: .medium)).foregroundStyle(Brand.quietText).accessibilityHidden(true)
            }
            .frame(width: 20)
            TextField("", text: $session.link)
                .textFieldStyle(.plain)
                .foregroundStyle(Brand.text)
                .focused($linkFocused)
                .prompt(model.t("home.placeholder"), when: session.link.isEmpty)
                .font(.system(size: 14.5))
                .accessibilityLabel(model.t("home.placeholder"))
                .onSubmit { session.fetch() }
            if linkText.isEmpty {
                pasteButton.buttonStyle(PrimaryButtonStyle())
            } else {
                Button(model.t("home.clear"), systemImage: "xmark") { session.clear() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(PlainButton(kind: .symbol))
                    .help(model.t("home.clear"))
                pasteButton.buttonStyle(PlainButton(kind: .inField))
                if !isShown {
                    Button { session.fetch() } label: {
                        HStack(spacing: 7) {
                            if fetching { ProgressView().controlSize(.small).tint(Color.white) }
                            Text(model.t("home.fetch"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    // A new link while one is loading replaces it, so the button stays on.
                    .disabled(!engine.isReady || session.isPaused)
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(height: 48)
        .background(Brand.field, in: RoundedRectangle(cornerRadius: 12, style: .circular))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .circular)
            .strokeBorder(linkFocused ? Brand.primary : Brand.stroke, lineWidth: linkFocused ? 1.5 : 1))
    }

    private var pasteButton: some View {
        Button { session.paste() } label: {
            if let until = session.pausedUntil, session.isPaused {
                // Counts down while lookups are paused.
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(Formatting.duration(max(0, until.timeIntervalSince(ctx.date)))).monospacedDigit()
                }
            } else {
                Text(model.t("home.paste"))
            }
        }
        .disabled(session.isPaused)
        .help(session.isPaused ? model.t("home.tooMany") : model.t("home.paste"))
    }

    /// Before a link: how it works, and the sites it works with.
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 28) {
                    ForEach(1..<4, id: \.self) { n in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text("\(n)").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Brand.primary)
                            Text(model.t("home.step\(n)")).font(.system(size: 14)).foregroundStyle(Brand.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Rectangle().fill(Brand.rule).frame(height: 1)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    SectionTitle(text: model.t("home.sites"))
                    Spacer(minLength: 0)
                    if let url = URL(string: model.shared.sites.listUrl) {
                        Link(destination: url) { Text(model.t("home.allSites")).font(.system(size: 13, weight: .medium)).underline() }
                            .foregroundStyle(Brand.primary)
                    }
                }
                FlowLayout(spacing: 8) {
                    ForEach(model.shared.sites.popular, id: \.self) { site in
                        HStack(spacing: 7) {
                            // The site's icon, once you've used the site.
                            if let icon = icons.icon(site: site) {
                                Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                                    .frame(width: 16, height: 16)
                                    .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                    .accessibilityHidden(true)
                            }
                            Text(site.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Brand.softText)
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 30)
                        .background(Brand.window, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            .card()
            Text(model.t("notice.text"))
                .font(.system(size: 12)).foregroundStyle(Brand.quietText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The video, or playlist, with everything there is to choose.
    private func details(_ info: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 20) {
                if info.isPlaylist {
                    SymbolTile(symbol: "list.bullet", size: 56)
                } else {
                    Thumbnail(url: info.thumbnail, duration: info.duration)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(info.title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Brand.text)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if !facts(info).isEmpty {
                        Text(facts(info)).font(.system(size: 14)).foregroundStyle(Brand.quietText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            ChoicesView(choices: binding, info: info, allowSection: !info.isPlaylist)
        }
        .card()
    }

    /// "Blender Foundation · 4 subtitle languages".
    private func facts(_ info: VideoInfo) -> String {
        var bits: [String] = []
        if let channel = info.channel, !channel.isEmpty { bits.append(channel) }
        if info.isPlaylist { bits.append(model.t("home.playlistFound", ["count": "\(info.entries.count)"])) }
        switch info.subtitleLanguages.count {
        case 0: break
        case 1: bits.append(model.t("home.oneSubtitle"))
        case let n: bits.append(model.t("home.manySubtitles", ["count": "\(n)"]))
        }
        return bits.joined(separator: " · ")
    }

    private func footer(_ info: VideoInfo) -> some View {
        HStack(spacing: 16) {
            Text(model.t("home.saveTo", ["folder": (model.saveFolder as NSString).abbreviatingWithTildeInPath]))
                .font(.system(size: 14)).foregroundStyle(Brand.quietText)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            // No Return shortcut here: Return in the link box looks up the link instead.
            if info.isPlaylist {
                Button(model.t("home.choosePlaylist")) { showPlaylist = true }
                    .buttonStyle(PrimaryButtonStyle(height: 44))
                    .disabled(info.entries.isEmpty)
            } else {
                Button(downloadTitle(info)) {
                    guard let choices else { return }
                    session.download(info, choices)
                }
                .buttonStyle(PrimaryButtonStyle(height: 44))
                .disabled(sectionInvalid)
            }
        }
        .padding(.vertical, 14)
        .pageWidth()
        .background(Brand.window)
        .overlay(alignment: .top) { Rectangle().fill(Brand.line).frame(height: 1) }
    }

    /// "Download 1080p, ~245 MB": the chosen quality, and about what it, or the chosen part, will take.
    private func downloadTitle(_ info: VideoInfo) -> String {
        guard let choices else { return model.t("home.download") }
        let preset = model.shared.presets.preset(id: choices.preset)
        var bits: [String] = []
        if preset.isAudio || preset.height != nil { bits.append(model.t(preset.label)) }
        else if preset.id == "video-best", let top = info.qualities.first?.height ?? info.bestTier { bits.append(ChoicesView.name(of: top)) }
        if let size = info.size(of: preset, start: choices.sectionStart, end: choices.sectionEnd) { bits.append("~" + Formatting.bytes(size)) }
        return bits.isEmpty ? model.t("home.download") : model.t("home.downloadWhat", ["what": bits.joined(separator: ", ")])
    }

    private var binding: Binding<DownloadChoices> {
        Binding(get: { choices ?? model.defaultChoices() }, set: { choices = $0 })
    }

    private var sectionInvalid: Bool {
        guard let choices else { return false }
        return ArgumentBuilder.section(start: choices.sectionStart, end: choices.sectionEnd) == .invalid
    }

    // The work is in HomeSession.
    private func useClipboard() { session.useClipboard() }
    private func fetch() { session.fetch() }
}

/// The qualities on the left, each with its size; the other options on the right. Everything is in view at once.
struct ChoicesView: View {
    @EnvironmentObject var model: AppModel
    @Binding var choices: DownloadChoices
    let info: VideoInfo?
    let allowSection: Bool

    private var preset: Preset { model.shared.presets.preset(id: choices.preset) }

    /// Only the qualities this video really has, tallest first.
    private var presets: [Preset] {
        let list = preset.isAudio ? model.shared.presets.audio : model.shared.presets.video
        return list.filter { $0.isAvailable(in: info) }
    }

    private var languages: [String] {
        if let info, !info.isPlaylist { return info.subtitleLanguages }
        return SettingsView.subtitleLanguages
    }

    /// Side by side when the card is wide enough, one under the other when it isn't.
    /// Decided by the card's own width, so long Tamil labels wrap instead of changing the layout.
    @State private var wide = true

    var body: some View {
        Group {
            if wide {
                HStack(alignment: .top, spacing: 32) {
                    qualities
                    options.frame(width: 330)
                }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    qualities
                    options
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { wide = $0 }
    }

    // MARK: Left: the quality

    private var qualities: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SectionTitle(text: model.t(preset.isAudio ? "home.audioFormat" : "home.quality"))
                Spacer(minLength: 0)
                Segments(options: [
                    Segment(value: false, title: model.t("home.kindVideo")),
                    Segment(value: true, title: model.t("home.kindAudio")),
                ], selection: Binding(get: { preset.isAudio }, set: switchKind))
            }
            VStack(spacing: 0) {
                ForEach(presets) { p in
                    QualityRow(name: model.t(p.label), nameWidth: nameWidth, note: note(for: p),
                               size: info?.size(of: p, start: choices.sectionStart, end: choices.sectionEnd).map { "~" + Formatting.bytes($0) },
                               selected: p.id == preset.id) { choose(p.id) }
                }
            }
            if preset.isAudio, let kbps = info?.audioKbps {
                Text(model.t("home.sourceAudio", ["kbps": "\(kbps)"]))
                    .font(.system(size: 13)).foregroundStyle(Brand.quietText)
                    .padding(.horizontal, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Audio formats have short names; "Best for any player" needs a wider column, and Tamil a wider one still.
    private var nameWidth: CGFloat { preset.isAudio ? 56 : model.language == "ta" ? 168 : 132 }

    private func note(for p: Preset) -> String? {
        if let h = p.height {
            var parts = [model.t(Self.sizeName(h))]
            if let fps = info?.qualities.first(where: { $0.height == h })?.fps { parts.append(model.t("home.fps", ["fps": "\(fps)"])) }
            return parts.joined(separator: ", ")
        }
        if p.id == "video-best", let top = info?.qualities.first {
            return model.t("home.upTo", ["quality": Self.name(of: top.height)])
        }
        return p.help.map { model.t($0) }
    }

    private static func sizeName(_ h: Int) -> String {
        switch h {
        case 2160...: return "quality.uhd"
        case 1440...: return "quality.qhd"
        case 1080...: return "quality.fhd"
        case 720...: return "quality.hd"
        case 480...: return "quality.sd"
        default: return "quality.small"
        }
    }

    /// "4K", "1080p", and so on.
    static func name(of height: Int) -> String { height >= 4320 ? "8K" : height >= 2160 ? "4K" : "\(height)p" }

    private func choose(_ id: String) {
        choices.preset = id
        if model.shared.presets.preset(id: id).isAudio && choices.subtitles == "embed" { choices.subtitles = "off" }
    }

    private func switchKind(_ audio: Bool) {
        guard audio != preset.isAudio else { return }
        if audio {
            choices.preset = model.shared.presets.audio.first?.id ?? choices.preset
            if choices.subtitles == "embed" { choices.subtitles = "off" }
        } else {
            let def = model.shared.presets.preset(id: model.defaultPreset)
            choices.preset = (!def.isAudio && def.isAvailable(in: info)) ? def.id : "video-best"
        }
    }

    // MARK: Right: everything else

    private var options: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: model.t("home.options")).frame(height: 34)
            VStack(spacing: 0) {
                if !preset.isAudio {
                    OptionRow(title: model.t("home.format"), value: choices.container.uppercased()) { close in
                        list(model.shared.presets.containers.map { DropdownItem(value: $0, title: model.t("container.\($0)")) },
                             chosen: choices.container) { choices.container = $0; close() }
                    }
                }
                OptionRow(title: model.t("home.subtitles"), value: subtitlesValue, enabled: !subtitlesUnavailable) { _ in subtitles }
                if allowSection {
                    OptionRow(title: model.t("home.section"), value: sectionValue, invalid: sectionIsInvalid) { _ in section }
                }
                OptionRow(title: model.t("home.sponsorBlock"), value: model.t("sponsor.\(choices.sponsorBlock)")) { close in
                    list(model.shared.presets.options.sponsorBlock.map { DropdownItem(value: $0, title: model.t("sponsor.\($0)")) },
                         chosen: choices.sponsorBlock) { choices.sponsorBlock = $0; close() }
                }
                OptionRow(title: model.t("home.extras"), value: model.t(choices.embedExtras ? "home.extrasAdd" : "home.extrasSkip"), last: true) { close in
                    list([DropdownItem(value: true, title: model.t("home.extrasAdd")), DropdownItem(value: false, title: model.t("home.extrasSkip"))],
                         chosen: choices.embedExtras) { choices.embedExtras = $0; close() }
                }
            }
        }
    }

    private func list<Value: Hashable>(_ items: [DropdownItem<Value>], chosen: Value, pick: @escaping (Value) -> Void) -> some View {
        DropdownList(items: items, isSelected: { $0 == chosen }, pick: pick).frame(width: 260)
    }

    private var subtitlesUnavailable: Bool {
        if let info, !info.isPlaylist, info.subtitleLanguages.isEmpty { return true }
        return false
    }

    /// "Off", "None", or the chosen languages.
    private var subtitlesValue: String {
        if subtitlesUnavailable { return model.t("home.none") }
        if choices.subtitles == "off" { return model.t("settings.subtitlesOff") }
        let names = choices.subtitleLanguages.map(LanguageNames.short)
        return names.prefix(2).joined(separator: ", ") + (names.count > 2 ? " +\(names.count - 2)" : "")
    }

    private var subtitleModes: [DropdownItem<String>] {
        var list = [DropdownItem(value: "off", title: model.t("settings.subtitlesOff"))]
        if !preset.isAudio { list.append(DropdownItem(value: "embed", title: model.t("settings.subtitlesEmbed"))) }
        list.append(DropdownItem(value: "srt", title: model.t("settings.subtitlesSrt")))
        return list
    }

    private var subtitles: some View {
        VStack(alignment: .leading, spacing: 0) {
            DropdownList(items: subtitleModes, isSelected: { $0 == choices.subtitles }) { choices.subtitles = $0 }
            if choices.subtitles != "off" {
                Rectangle().fill(Brand.rule).frame(height: 1)
                DropdownList(items: languages.map { DropdownItem(value: $0, title: LanguageNames.name($0)) },
                             isSelected: { choices.subtitleLanguages.contains($0) }, maxHeight: 220, pick: toggleLanguage)
                Rectangle().fill(Brand.rule).frame(height: 1)
                Toggle(model.t("home.autoSubtitles"), isOn: $choices.autoSubtitles)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
            }
        }
        .frame(width: 290)
    }

    /// Adds or removes a language, keeping at least one.
    private func toggleLanguage(_ code: String) {
        if choices.subtitleLanguages.contains(code) {
            if choices.subtitleLanguages.count > 1 { choices.subtitleLanguages.removeAll { $0 == code } }
        } else {
            choices.subtitleLanguages.append(code)
        }
    }

    private var sectionIsInvalid: Bool {
        ArgumentBuilder.section(start: choices.sectionStart, end: choices.sectionEnd) == .invalid
    }

    /// "Whole video", or "1:30–4:00".
    private var sectionValue: String {
        let start = choices.sectionStart.trimmingCharacters(in: .whitespaces), end = choices.sectionEnd.trimmingCharacters(in: .whitespaces)
        if start.isEmpty && end.isEmpty { return model.t("home.wholeVideo") }
        return (start.isEmpty ? "0:00" : start) + "–" + (end.isEmpty ? (info?.duration.map { Formatting.duration($0) } ?? "…") : end)
    }

    private var section: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(model.t("home.sectionFrom"))
                OutlinedField(prompt: "0:00", text: $choices.sectionStart, label: model.t("home.sectionFrom"), invalid: sectionIsInvalid, centered: true)
                Text(model.t("home.sectionTo"))
                OutlinedField(prompt: Formatting.duration(info?.duration), text: $choices.sectionEnd, label: model.t("home.sectionTo"),
                              invalid: sectionIsInvalid, centered: true)
            }
            .font(.system(size: 13, weight: .medium))
            Text(model.t(sectionIsInvalid ? "home.sectionInvalid" : "home.sectionHelp"))
                .font(.system(size: 12))
                .foregroundStyle(sectionIsInvalid ? Brand.danger : Brand.quietText)
                .fixedSize(horizontal: false, vertical: true)
            if !(choices.sectionStart.isEmpty && choices.sectionEnd.isEmpty) {
                Button(model.t("home.wholeVideo")) { choices.sectionStart = ""; choices.sectionEnd = "" }
                    .buttonStyle(PlainButton())
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}

/// One quality: its name, what it is, and about how big the file will be.
struct QualityRow: View {
    let name: String
    let nameWidth: CGFloat
    let note: String?
    let size: String?
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Circle().fill(selected ? Brand.primary : Color.clear)
                    .frame(width: 8, height: 8)
                    .frame(width: 16, height: 16)
                    .background(Brand.field, in: Circle())
                    .overlay(Circle().strokeBorder(selected ? Brand.primary : Brand.stroke, lineWidth: 1.5))
                Text(name).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: nameWidth, alignment: .leading)
                Text(note ?? "").font(.system(size: 13)).foregroundStyle(selected ? Brand.softText : Brand.quietText).lineLimit(1)
                Spacer(minLength: 8)
                if let size { Text(size).font(.system(size: 14, weight: .semibold)).monospacedDigit() }
            }
            .foregroundStyle(Brand.text)
            .padding(.horizontal, 14)
            .frame(height: 43)
            .background(selected ? Brand.primaryTint : hover ? Brand.window : Color.clear,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(note ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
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
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.t("playlist.title")).font(.system(size: 19, weight: .semibold))
                Text(info.title).font(.system(size: 14)).foregroundStyle(Brand.quietText).lineLimit(1)
            }
            HStack(spacing: 8) {
                Button(model.t("playlist.selectAll")) { chosen = Set(info.entries.map(\.url)) }.buttonStyle(PlainButton())
                Button(model.t("playlist.selectNone")) { chosen = [] }.buttonStyle(PlainButton())
                Spacer()
                Text(model.t("playlist.selected", ["count": "\(chosen.count)"])).font(.system(size: 13)).foregroundStyle(Brand.quietText).monospacedDigit()
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(info.entries) { entry in
                        Toggle(isOn: Binding(get: { chosen.contains(entry.url) },
                                             set: { if $0 { chosen.insert(entry.url) } else { chosen.remove(entry.url) } })) {
                            HStack(spacing: 12) {
                                Text(entry.title).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(Formatting.duration(entry.duration)).foregroundStyle(Brand.quietText).monospacedDigit()
                            }
                            .padding(.leading, 4)
                        }
                        .toggleStyle(.checkbox)
                        .font(.system(size: 13))
                        .frame(height: 36)
                        .overlay(alignment: .bottom) { Rectangle().fill(Brand.rule).frame(height: 1) }
                    }
                }
                .padding(.horizontal, 14)
            }
            .frame(minHeight: 280)
            .background(Brand.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Brand.line))
            HStack(spacing: 8) {
                Spacer()
                Button(model.t("common.cancel"), action: onCancel).keyboardShortcut(.cancelAction).buttonStyle(PlainButton())
                Button(model.t("playlist.download", ["count": "\(chosen.count)"])) {
                    onDownload(info.entries.filter { chosen.contains($0.url) })
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(chosen.isEmpty)
            }
        }
        .foregroundStyle(Brand.text)
        .tint(Brand.primary)
        .padding(22)
        .frame(width: 620, height: 540)
        .background(Brand.card)
    }
}
