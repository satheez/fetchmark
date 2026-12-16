import AppKit
import FetchmarkCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager

    /// The page's state lives in the app, so it's still here when you come back from another page.
    @ObservedObject private var session = AppModel.shared.home
    @State private var showPlaylist = false

    private var link: String { get { session.link } nonmutating set { session.link = newValue } }
    private var info: VideoInfo? { get { session.info } nonmutating set { session.info = newValue } }
    private var infoURL: String { get { session.infoURL } nonmutating set { session.infoURL = newValue } }
    private var fetching: Bool { get { session.fetching } nonmutating set { session.fetching = newValue } }
    private var message: String? { session.message }
    private var isError: Bool { session.isError }
    private var choices: DownloadChoices? { get { session.choices } nonmutating set { session.choices = newValue } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                hero
                EngineCard()
                if fetching {
                    FetchingCard(host: FetchingCard.host(of: link), text: model.t("home.fetching"), here: model.t("home.thisMac"))
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
                if let message {
                    Label(message, systemImage: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(isError ? Color.red : Color.green)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                if let info, choices != nil, !fetching {
                    if info.isPlaylist { playlistCard(info) } else { videoCard(info) }
                } else if !fetching {
                    welcome
                }
                Text(model.t("notice.text"))
                    .font(.caption).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 32)
            .padding(.top, 18)
            .padding(.bottom, 28)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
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
                        model.queue.add(model.request(url: e.url, choices: c, noPlaylist: true), title: e.title, thumbnail: nil,
                                        duration: e.duration)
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
        VStack(alignment: .leading, spacing: 18) {
            // Once a video is shown, the title steps aside so its choices fit in the window.
            if info == nil { heroTitle.transition(.opacity.combined(with: .move(edge: .top))) }
            linkBar
        }
        .animation(.snappy(duration: 0.3), value: info == nil)
    }

    private var heroTitle: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 54, height: 54)
                .shadow(color: Brand.pink.opacity(0.35), radius: 10, y: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.t("home.title"))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text(model.t("app.tagline")).font(.title3).foregroundStyle(.secondary)
            }
        }
    }

    @FocusState private var linkFocused: Bool

    private var linkBar: some View {
        let empty = link.trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(spacing: 10) {
            Image(systemName: "link").font(.system(size: 16, weight: .semibold)).foregroundStyle(Brand.pink)
                .padding(.leading, 6)
            TextField("", text: $session.link, prompt: Text(model.t("home.placeholder")))
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .focused($linkFocused)
                .onSubmit(fetch)
            if !empty {
                Button(model.t("home.clear"), systemImage: "xmark", action: clear)
                    .buttonStyle(IconButtonStyle(tint: .secondary))
                    .help(model.t("home.clear"))
            }
            Button(action: paste) {
                if let until = session.pausedUntil, session.isPaused {
                    // Counts down while lookups are paused.
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Label(Formatting.duration(max(0, until.timeIntervalSince(ctx.date))), systemImage: "hourglass")
                            .monospacedDigit()
                    }
                } else {
                    Label(model.t("home.paste"), systemImage: "doc.on.clipboard")
                }
            }
            .buttonStyle(SoftButtonStyle(height: 40))
            .disabled(session.isPaused)
            .help(session.isPaused ? model.t("home.tooMany") : model.t("home.paste"))
            Button(action: fetch) {
                HStack(spacing: 6) {
                    if fetching { ProgressView().controlSize(.small).tint(.white) }
                    Text(model.t("home.fetch"))
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(GradientButtonStyle(height: 40))
            // A new link while one is loading replaces it, so the button stays on.
            .disabled(empty || !engine.isReady || session.isPaused)
        }
        .padding(8)
        .padding(.leading, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(linkFocused ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Color.primary.opacity(0.1)),
                              lineWidth: linkFocused ? 2 : 1)
        }
        .shadow(color: (linkFocused ? Brand.pink : Color.black).opacity(linkFocused ? 0.25 : 0.08), radius: 16, y: 6)
        .animation(.easeOut(duration: 0.2), value: linkFocused)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                step(1, "doc.on.clipboard", "home.step1")
                step(2, "slider.horizontal.3", "home.step2")
                step(3, "folder", "home.step3")
            }

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(model.t("home.sites"), systemImage: "globe").font(.headline)
                    Spacer()
                    if let url = URL(string: model.shared.sites.listUrl) {
                        Link(destination: url) {
                            Label(model.t("home.allSites"), systemImage: "arrow.up.right")
                                .font(.callout.weight(.medium))
                        }
                        .foregroundStyle(Brand.pink)
                    }
                }
                FlowLayout(spacing: 8) {
                    ForEach(model.shared.sites.popular, id: \.self) { site in
                        HStack(spacing: 7) {
                            Text(String(site.prefix(1)))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(Brand.placeholder(for: site)))
                            Text(site).font(.callout.weight(.medium))
                        }
                        .padding(.leading, 5).padding(.trailing, 11).padding(.vertical, 5)
                        .background(Capsule().fill(Color.primary.opacity(0.055)))
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07)))
                    }
                }
            }
            .card(padding: 20)
        }
    }

    private func step(_ n: Int, _ icon: String, _ key: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Brand.gradient).frame(width: 40, height: 40)
                Image(systemName: icon).foregroundStyle(.white).font(.system(size: 16, weight: .semibold))
            }
            .shadow(color: Brand.pink.opacity(0.25), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(String(format: "%02d", n))
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Brand.gradient)
                Text(model.t(key)).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card(padding: 16)
    }

    /// The top of the video card: the picture, blurred behind the title, with the facts as chips.
    private func header<Picture: View, Chips: View>(title: String, channel: String?, seed: String, thumbnail: String?,
                                                    @ViewBuilder picture: () -> Picture,
                                                    @ViewBuilder chips: () -> Chips) -> some View {
        HStack(alignment: .center, spacing: 20) {
            picture()
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let channel {
                    Label(channel, systemImage: "person.crop.circle.fill")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
                HStack(spacing: 6) { chips() }
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // The GeometryReader takes the header's size, so a large picture can't stretch the backdrop past it.
            GeometryReader { geo in
                ZStack {
                    Rectangle().fill(Brand.placeholder(for: seed))
                    if let thumbnail, let u = URL(string: thumbnail) {
                        AsyncImage(url: u) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: { Color.clear }
                        .frame(width: geo.size.width, height: geo.size.height)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .blur(radius: 40)
                .scaleEffect(1.4)
            }
            .overlay(LinearGradient(colors: [.black.opacity(0.6), .black.opacity(0.3)], startPoint: .leading, endPoint: .trailing))
            .clipped()
            // .clipped() hides the picture past the header but doesn't stop it taking clicks there. A wide thumbnail
            // filled into the short header reaches up over the link bar, so without this the box, its clear button
            // and Paste stop responding once a video is shown.
            .allowsHitTesting(false)
        }
        .clipped()
        .contentShape(Rectangle())
    }

    private func chip(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(0.18)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.22)))
    }

    private func videoCard(_ info: VideoInfo) -> some View {
        VStack(spacing: 0) {
            header(title: info.title, channel: info.channel, seed: info.title, thumbnail: info.thumbnail) {
                Thumbnail(url: info.thumbnail, seed: info.title, width: 208, duration: info.duration)
            } chips: {
                if let top = info.qualities.first { chip(ChoicesView.name(of: top, model), "sparkles.tv") }
                else if let h = info.bestTier { chip(h >= 2160 ? "4K" : "\(h)p", "sparkles.tv") }
                if !info.subtitleLanguages.isEmpty { chip("\(info.subtitleLanguages.count)", "captions.bubble") }
            }
            VStack(alignment: .leading, spacing: 18) {
                ChoicesView(choices: binding, info: info, allowSection: true)
                footer(title: model.t("home.download"), icon: "arrow.down") {
                    guard let choices else { return }
                    let request = model.request(url: info.url ?? infoURL, choices: choices, noPlaylist: true)
                    model.queue.add(request, title: info.title, thumbnail: info.thumbnail, duration: info.duration)
                    done()
                }
            }
            .padding(22)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .modifier(CardBackground(padding: 0, radius: 20))
    }

    private func playlistCard(_ info: VideoInfo) -> some View {
        VStack(spacing: 0) {
            header(title: info.title, channel: info.channel, seed: info.title, thumbnail: nil) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.placeholder(for: info.title))
                    Image(systemName: "list.and.film").font(.system(size: 34)).foregroundStyle(.white)
                }
                .frame(width: 160, height: 90)
            } chips: {
                chip(model.t("home.playlistFound", ["count": "\(info.entries.count)"]), "list.bullet")
            }
            VStack(alignment: .leading, spacing: 18) {
                ChoicesView(choices: binding, info: info, allowSection: false)
                footer(title: model.t("home.choosePlaylist"), icon: "checklist") { showPlaylist = true }
                    .disabled(info.entries.isEmpty)
            }
            .padding(22)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .modifier(CardBackground(padding: 0, radius: 20))
    }

    private func footer(title: String, icon: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill").foregroundStyle(Brand.pink)
            Text(model.t("home.saveTo", ["folder": (model.saveFolder as NSString).abbreviatingWithTildeInPath]))
                .font(.callout).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(action: action) {
                Label(title, systemImage: icon)
            }
            .buttonStyle(GradientButtonStyle(height: 42))
            // No Return shortcut here: Return in the link box looks up the link instead.
            .disabled(sectionInvalid)
        }
        .padding(.top, 16)
        .overlay(alignment: .top) { Divider() }
    }

    private var binding: Binding<DownloadChoices> {
        Binding(get: { choices ?? model.defaultChoices() }, set: { choices = $0 })
    }

    private var sectionInvalid: Bool {
        guard let choices else { return false }
        return ArgumentBuilder.section(start: choices.sectionStart, end: choices.sectionEnd) == .invalid
    }

    // MARK: Actions (the work is in HomeSession)

    private func clear() { session.clear() }
    private func paste() { session.paste() }
    private func useClipboard() { session.useClipboard() }
    private func fetch() { session.fetch() }
    private func done() { session.done() }
}

/// Video or audio, the quality and the file type on the left; subtitles and the other options on the right.
/// Everything is visible at once, and each list opens in a small panel over the page, so the page never grows.
struct ChoicesView: View {
    @EnvironmentObject var model: AppModel
    @Binding var choices: DownloadChoices
    let info: VideoInfo?
    let allowSection: Bool

    private static let leftWidth: CGFloat = 292

    private var preset: Preset { model.shared.presets.preset(id: choices.preset) }

    /// Only the qualities this video really has, tallest first.
    private var tiles: [Preset] {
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
                HStack(alignment: .top, spacing: 22) {
                    basics.frame(width: Self.leftWidth, alignment: .leading)
                    extras
                }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    basics
                    extras
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { wide = $0 }
    }

    // MARK: Left: what to save

    private var basics: some View {
        VStack(alignment: .leading, spacing: 16) {
            field("home.kind") {
                PillPicker(options: [
                    PillOption(value: false, title: model.t("home.kindVideo"), icon: "film"),
                    PillOption(value: true, title: model.t("home.kindAudio"), icon: "music.note"),
                ], selection: Binding(get: { preset.isAudio }, set: switchKind))
            }
            field(preset.isAudio ? "home.audioFormat" : "home.quality") {
                Dropdown(icon: preset.isAudio ? "waveform" : "sparkles.tv", items: qualityItems,
                         selection: Binding(get: { choices.preset }, set: choose), width: Self.leftWidth,
                         openOnDemo: model.demoOpenQuality)
            }
            if !preset.isAudio {
                field("home.format") {
                    Dropdown(icon: "doc", items: model.shared.presets.containers.map {
                        DropdownItem(value: $0, title: model.t("container.\($0)"))
                    }, selection: $choices.container, width: Self.leftWidth)
                }
            }
            Label(helpText, systemImage: "info.circle.fill")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var qualityItems: [DropdownItem<String>] {
        tiles.map { p in
            DropdownItem(value: p.id, title: model.t(p.label), note: note(for: p), icon: icon(for: p))
        }
    }

    private func icon(for p: Preset) -> String {
        if p.isAudio { return "waveform" }
        switch p.id {
        case "video-best": return "sparkles"
        case "video-compat": return "checkmark.seal"
        default: return "play.rectangle"
        }
    }

    private func note(for p: Preset) -> String? {
        if let h = p.height {
            var parts = [model.t(Self.sizeName(h))]
            if let fps = info?.qualities.first(where: { $0.height == h })?.fps { parts.append(model.t("home.fps", ["fps": "\(fps)"])) }
            return parts.joined(separator: " · ")
        }
        if p.id == "video-best", let top = info?.qualities.first {
            return model.t("home.upTo", ["quality": Self.name(of: top, model)])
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

    /// "4K · 60 fps", "1080p", and so on.
    static func name(of q: QualityLevel, _ model: AppModel) -> String {
        let size = q.height >= 4320 ? "8K" : q.height >= 2160 ? "4K" : "\(q.height)p"
        guard let fps = q.fps else { return size }
        return size + " · " + model.t("home.fps", ["fps": "\(fps)"])
    }

    private var helpText: String {
        var text = preset.help.map { model.t($0) } ?? model.t("home.resolutionHelp")
        if preset.isAudio, let kbps = info?.audioKbps { text += " · " + model.t("home.sourceAudio", ["kbps": "\(kbps)"]) }
        return text
    }

    private func field<Content: View>(_ key: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            FieldTitle(text: model.t(key))
            content()
        }
    }

    private func choose(_ id: String) {
        choices.preset = id
        if model.shared.presets.preset(id: id).isAudio && choices.subtitles == "embed" { choices.subtitles = "off" }
    }

    // MARK: Right: extras

    private var extras: some View {
        VStack(alignment: .leading, spacing: 7) {
            FieldTitle(text: model.t("home.options"))
            VStack(spacing: 0) {
                OptionRow(icon: "captions.bubble", title: model.t("home.subtitles"),
                          note: subtitlesUnavailable ? model.t("home.noSubtitles") : nil) {
                    if !subtitlesUnavailable { subtitles }
                }
                if allowSection {
                    Divider().padding(.leading, 52)
                    OptionRow(icon: "scissors", title: model.t("home.section"), note: sectionNote, noteIsError: sectionIsInvalid) {
                        section
                    }
                }
                Divider().padding(.leading, 52)
                OptionRow(icon: "forward.end", title: model.t("home.sponsorBlock")) {
                    Dropdown(icon: "forward.end.fill", items: model.shared.presets.options.sponsorBlock.map {
                        DropdownItem(value: $0, title: model.t("sponsor.\($0)"))
                    }, selection: $choices.sponsorBlock, width: 200)
                }
                Divider().padding(.leading, 52)
                OptionRow(icon: "photo.on.rectangle", title: model.t("home.embedExtras")) {
                    Toggle("", isOn: $choices.embedExtras).labelsHidden().toggleStyle(.switch).tint(Brand.pink)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        }
    }

    private var subtitlesUnavailable: Bool {
        if let info, !info.isPlaylist, info.subtitleLanguages.isEmpty { return true }
        return false
    }

    private var sectionIsInvalid: Bool {
        ArgumentBuilder.section(start: choices.sectionStart, end: choices.sectionEnd) == .invalid
    }

    private var sectionNote: String { model.t(sectionIsInvalid ? "home.sectionInvalid" : "home.sectionHelp") }

    private var subtitleModes: [DropdownItem<String>] {
        var list = [DropdownItem(value: "off", title: model.t("settings.subtitlesOff"))]
        if !preset.isAudio { list.append(DropdownItem(value: "embed", title: model.t("settings.subtitlesEmbed"))) }
        list.append(DropdownItem(value: "srt", title: model.t("settings.subtitlesSrt")))
        return list
    }

    private var subtitles: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Dropdown(icon: "captions.bubble.fill", items: subtitleModes, selection: $choices.subtitles, width: 200)
            if choices.subtitles != "off" {
                Dropdown(icon: "globe",
                         title: choices.subtitleLanguages.map(LanguageNames.short).joined(separator: ", "),
                         items: languages.map { DropdownItem(value: $0, title: LanguageNames.name($0)) },
                         isSelected: { choices.subtitleLanguages.contains($0) },
                         pick: toggleLanguage,
                         width: 200,
                         closeOnPick: false)
                Toggle(model.t("home.autoSubtitles"), isOn: $choices.autoSubtitles)
                    .toggleStyle(.checkbox)
                    .font(.callout)
            }
        }
    }

    /// Adds or removes a language, keeping at least one.
    private func toggleLanguage(_ code: String) {
        if choices.subtitleLanguages.contains(code) {
            if choices.subtitleLanguages.count > 1 { choices.subtitleLanguages.removeAll { $0 == code } }
        } else {
            choices.subtitleLanguages.append(code)
        }
    }

    private var section: some View {
        HStack(spacing: 8) {
            Text(model.t("home.sectionFrom")).font(.callout).foregroundStyle(.secondary)
            timeField("0:00", text: $choices.sectionStart)
            Text(model.t("home.sectionTo")).font(.callout).foregroundStyle(.secondary)
            timeField(Formatting.duration(info?.duration), text: $choices.sectionEnd)
        }
        .fixedSize()
    }

    private func timeField(_ prompt: String, text: Binding<String>) -> some View {
        TextField("", text: text, prompt: Text(prompt))
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .multilineTextAlignment(.center)
            .frame(width: 70, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(sectionIsInvalid ? Color.red.opacity(0.7) : Color.primary.opacity(0.1)))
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
}

/// One line of "More options": a symbol, a title with an optional note under it, and the control on the right.
struct OptionRow<Control: View>: View {
    let icon: String
    let title: String
    var note: String?
    var noteIsError = false
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Brand.pink)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Brand.pink.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note).font(.caption).foregroundStyle(noteIsError ? Color.red : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Long notes wrap instead of pushing the control off the card.
            .frame(idealWidth: 160, maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 12)
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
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
