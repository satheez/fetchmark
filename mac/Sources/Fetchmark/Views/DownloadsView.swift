import FetchmarkCore
import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var queue: DownloadQueue

    var body: some View {
        VStack(spacing: 20) {
            PageHeader(title: model.t("downloads.title")) {
                if !queue.items.isEmpty {
                    Button(model.t("downloads.pauseAll")) { queue.pauseAll() }.disabled(!queue.canPauseAny)
                    Button(model.t("downloads.resumeAll")) { queue.resumeAll() }.disabled(!queue.canResumeAny)
                    Button(model.t("downloads.clearFinished")) { queue.clearFinished() }.disabled(!queue.items.contains { $0.isFinished })
                }
            }
            .buttonStyle(PlainButton())
            .pageWidth()
            if queue.items.isEmpty {
                EmptyPage(icon: "arrow.down.to.line", text: model.t("downloads.empty")) {
                    Button(model.t("downloads.newDownload")) { model.page = .download }.buttonStyle(PrimaryButtonStyle())
                }
                .pageWidth()
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(queue.items) { item in
                            DownloadRow(item: item)
                                .overlay(alignment: .top) { if item.id != queue.items.first?.id { Rectangle().fill(Brand.rule).frame(height: 1) } }
                        }
                    }
                    .padding(.horizontal, 20)
                    .card(padding: 0)
                    .pageWidth()
                    .padding(.bottom, 24)
                }
            }
        }
        .padding(.top, 8)
    }
}

/// One download: the site it comes from, how it's doing, and what can be done about it, in words.
struct DownloadRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager
    @ObservedObject var item: DownloadItem

    var body: some View {
        HStack(spacing: 16) {
            SiteIcon(url: item.request.url, size: 26) { SymbolTile(symbol: item.preset.isAudio ? "music.note" : "film") }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(item.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Brand.text).lineLimit(1)
                    Spacer(minLength: 0)
                    stateLabel.fixedSize()
                }
                bar
                Text(meta).font(.system(size: 13)).monospacedDigit().foregroundStyle(Brand.quietText)
                    .lineLimit(1).truncationMode(.tail)
                if let note {
                    Text(note).font(.system(size: 13))
                        .foregroundStyle(item.state == .failed && !item.isInterrupted ? Brand.danger : Brand.quietText)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) { buttons }.frame(minWidth: 186, alignment: .trailing)
        }
        .padding(.vertical, 16)
        .contextMenu {
            if let path = item.filePath, item.state == .done || item.state == .exists {
                Button(model.t("downloads.open")) { model.open(path) }
                Button(model.t("downloads.showInFinder")) { model.reveal(path) }
            }
            if item.isFinished { Button(model.t("downloads.remove")) { model.queue.remove(item) } }
        }
    }

    /// Burgundy while it moves, slate when it has stopped.
    @ViewBuilder private var bar: some View {
        switch item.state {
        case .starting, .processing: ProgressBar(fraction: nil)
        case .downloading: ProgressBar(fraction: item.fraction ?? 0)
        case .queued, .paused, .failed:
            if let fraction = item.fraction { ProgressBar(fraction: fraction, stopped: true) }
        default: EmptyView()
        }
    }

    private var percent: String? { item.fraction.map { "\(Int($0 * 100))%" } }

    @ViewBuilder private var stateLabel: some View {
        switch item.state {
        case .queued: label(model.t("downloads.queued"), Brand.quietText)
        case .starting: label(model.t("downloads.starting"), Brand.primary)
        case .downloading: label(percent ?? model.t("downloads.downloading"), Brand.primary)
        case .processing: label(model.t("downloads.processing"), Brand.primary)
        case .paused, .failed:
            if item.isInterrupted, let percent { label(model.t("downloads.interruptedAt", ["percent": percent]), Brand.secondaryText) }
            else if item.state == .failed { label(model.t("downloads.failed"), Brand.danger, "exclamationmark.triangle.fill") }
            else { label(percent.map { model.t("downloads.pausedAt", ["percent": $0]) } ?? model.t("downloads.paused"), Brand.secondaryText) }
        case .exists: label(model.t("downloads.exists"), Brand.secondaryText)
        case .done: label(model.t("downloads.done"), Brand.quietText)
        case .cancelled: label(model.t("downloads.cancelled"), Brand.quietText)
        }
    }

    private func label(_ text: String, _ color: Color, _ symbol: String? = nil) -> some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 11)).accessibilityHidden(true) }
            Text(text).monospacedDigit()
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(color)
    }

    /// "1080p · 255 of 412 MB · 4.2 MB/s · 0:41 left", or "M4A · 30:30 · 28.7 MB" once it isn't moving.
    private var meta: String {
        let r = item.request
        var bits = [model.t(item.preset.label)]
        if !item.preset.isAudio && r.container != "mp4" { bits.append(r.container.uppercased()) }
        if r.subtitles != "off" { bits.append(model.t("home.subtitles") + " " + r.subtitleLanguages) }
        if case .range = ArgumentBuilder.section(start: r.sectionStart, end: r.sectionEnd) {
            bits.append((r.sectionStart.isEmpty ? "0:00" : r.sectionStart) + "–" + (r.sectionEnd.isEmpty ? "…" : r.sectionEnd))
        }
        if [.downloading, .paused, .failed].contains(item.state), let have = item.downloaded, have > 0 {
            if let total = item.size, total >= have {
                let p = Formatting.pair(have, of: total)
                bits.append(model.t("downloads.sizeOf", ["done": p.done, "total": p.total]))
            } else {
                bits.append(Formatting.bytes(have))
            }
            if item.state == .downloading && !item.detail.isEmpty { bits.append(item.detail) }
        } else {
            let length = Formatting.duration(item.duration), size = Formatting.bytes(item.size)
            if !length.isEmpty { bits.append(length) }
            if !size.isEmpty { bits.append((item.state == .done ? "" : "~") + size) }
        }
        return bits.joined(separator: " · ")
    }

    /// What went wrong, or what there is to decide.
    private var note: String? {
        if let error = item.error { return error }
        if item.state == .exists, let path = item.filePath { return model.t("downloads.existsText", ["file": (path as NSString).lastPathComponent]) }
        return item.state == .paused && !item.detail.isEmpty ? item.detail : nil
    }

    @ViewBuilder private var buttons: some View {
        if item.state == .done, let path = item.filePath {
            plain("downloads.show", help: "downloads.showInFinder") { model.reveal(path) }
            plain("downloads.open") { model.open(path) }
        }
        if item.state == .exists {
            plain("downloads.replace") { model.queue.replaceExisting(item) }
            plain("downloads.keepBoth") { model.queue.keepBoth(item) }
        }
        if item.state == .failed && item.errorKind == "engineOutdated" {
            plain("settings.update") { Task { await engine.install(update: true); model.queue.resume(item) } }
                .disabled(engine.isWorking)
        }
        if item.canPause { plain("downloads.pause") { model.queue.pause(item) } }
        if item.canResume {
            plain(item.carriesOn ? "downloads.resume" : "downloads.retry", kind: .resume) { model.queue.resume(item) }
        }
        if item.isActive || item.state == .queued || item.state == .paused { plain("downloads.cancel") { model.queue.cancel(item) } }
        if item.isFinished {
            Button(model.t("downloads.remove"), systemImage: "xmark") { model.queue.remove(item) }
                .labelStyle(.iconOnly)
                .buttonStyle(PlainButton(kind: .symbol))
                .help(model.t("downloads.removeHelp"))
        }
    }

    private func plain(_ key: String, help: String? = nil, kind: PlainButton.Kind = .outline, action: @escaping @MainActor () -> Void) -> some View {
        Button(model.t(key), action: action)
            .buttonStyle(PlainButton(kind: kind))
            .help(model.t(help ?? key))
    }
}
