import FetchmarkCore
import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var queue: DownloadQueue

    var body: some View {
        Group {
            if queue.items.isEmpty {
                EmptyPage(icon: "arrow.down", title: model.t("downloads.title"), text: model.t("downloads.empty")) {
                    Button { model.page = .download } label: { Label(model.t("downloads.newDownload"), systemImage: "plus") }
                        .buttonStyle(GradientButtonStyle())
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        stats
                        LazyVStack(spacing: 12) {
                            ForEach(queue.items) { item in
                                DownloadRow(item: item).card(padding: 14)
                            }
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 20)
                    .frame(maxWidth: 920)
                    .frame(maxWidth: .infinity)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .toolbar {
            ToolbarItem {
                Button(model.t("downloads.clearFinished"), systemImage: "checkmark.circle.badge.xmark") { queue.clearFinished() }
                    .disabled(!queue.items.contains { $0.isFinished })
                    .help(model.t("downloads.clearFinished"))
            }
        }
    }

    /// Three numbers at the top: running, waiting and done.
    private var stats: some View {
        HStack(spacing: 12) {
            stat(queue.items.filter(\.isActive).count, "downloads.downloading", "arrow.down.circle.fill", Brand.pink)
            stat(queue.items.filter { $0.state == .queued }.count, "downloads.queued", "hourglass", Brand.violet)
            stat(queue.items.filter { $0.state == .done }.count, "downloads.done", "checkmark.circle.fill", .green)
        }
    }

    private func stat(_ count: Int, _ key: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.14)))
            VStack(alignment: .leading, spacing: 0) {
                Text("\(count)").font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                Text(model.t(key).replacingOccurrences(of: "…", with: "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 12, radius: 14)
    }
}

/// A big symbol in the logo's gradient, a title, a line of text and an optional button.
struct EmptyPage<Action: View>: View {
    let icon: String
    let title: String
    let text: String
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Brand.gradient).frame(width: 84, height: 84)
                    .shadow(color: Brand.pink.opacity(0.35), radius: 18, y: 8)
                Image(systemName: icon).font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
            }
            .padding(.bottom, 6)
            Text(title).font(.system(size: 22, weight: .bold, design: .rounded))
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            action().padding(.top, 6)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DownloadRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager
    @ObservedObject var item: DownloadItem

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack(alignment: .bottomLeading) {
                Thumbnail(url: item.thumbnail, seed: item.title, width: 136)
                Image(systemName: item.preset.isAudio ? "music.note" : "film")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(Circle().fill(.black.opacity(0.55)))
                    .padding(6)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    Text(item.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    stateLabel
                }
                Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                progress
                Text(item.error ?? (item.detail.isEmpty ? " " : item.detail))
                    .font(.caption)
                    .foregroundStyle(item.error == nil ? Color.secondary : Color.red)
                    .monospacedDigit()
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 77, alignment: .leading)
            buttons.frame(width: 116, alignment: .trailing)
        }
    }

    /// The same height on every row, so the rows line up whatever their state.
    @ViewBuilder private var progress: some View {
        switch item.state {
        case .downloading: GradientProgress(fraction: item.fraction ?? 0)
        case .starting, .processing: GradientProgress(fraction: nil)
        case .queued: GradientProgress(fraction: nil, busy: false)
        case .done: GradientProgress(fraction: 1)
        default: Color.clear.frame(height: 6)
        }
    }

    /// "1080p · 10:35 · 245 MB · MKV · Subtitles · 1:30–2:00".
    private var summary: String {
        let r = item.request
        var bits = [model.presetLabel(item.preset.id)]
        let length = Formatting.duration(item.duration)
        if !length.isEmpty { bits.append(length) }
        let size = Formatting.bytes(item.size)
        if !size.isEmpty { bits.append((item.state == .done ? "" : "~") + size) }
        if !item.preset.isAudio && r.container != "mp4" { bits.append(r.container.uppercased()) }
        if r.subtitles != "off" { bits.append(model.t("home.subtitles") + " " + r.subtitleLanguages) }
        if case .range = ArgumentBuilder.section(start: r.sectionStart, end: r.sectionEnd) {
            bits.append((r.sectionStart.isEmpty ? "0:00" : r.sectionStart) + "–" + (r.sectionEnd.isEmpty ? "…" : r.sectionEnd))
        }
        return bits.joined(separator: " · ")
    }

    @ViewBuilder private var stateLabel: some View {
        switch item.state {
        case .queued: Pill(text: model.t("downloads.queued"), systemImage: "hourglass")
        case .starting: Pill(text: model.t("downloads.starting"), systemImage: "hourglass", tint: Brand.violet)
        case .downloading:
            Pill(text: model.t("downloads.downloading") + (item.fraction.map { " \(Int($0 * 100))%" } ?? ""),
                 systemImage: "arrow.down", tint: Brand.pink)
        case .processing: Pill(text: model.t("downloads.processing"), systemImage: "gearshape.2", tint: Brand.violet)
        case .done: Pill(text: model.t("downloads.done"), systemImage: "checkmark.circle.fill", tint: .green)
        case .failed: Pill(text: model.t("downloads.failed"), systemImage: "xmark.octagon.fill", tint: .red)
        case .cancelled: Pill(text: model.t("downloads.cancelled"), systemImage: "xmark.circle")
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 8) {
            if item.state == .done, let path = item.filePath {
                Button(model.t("downloads.showInFinder"), systemImage: "folder") { model.reveal(path) }
                    .buttonStyle(IconButtonStyle())
                    .help(model.t("downloads.showInFinder"))
                Button(model.t("downloads.open"), systemImage: "play.fill") { model.open(path) }
                    .buttonStyle(IconButtonStyle(filled: true))
                    .help(model.t("downloads.open"))
            }
            if item.state == .failed && item.errorKind == "engineOutdated" {
                Button(model.t("settings.update"), systemImage: "arrow.down.app") {
                    Task { await engine.install(update: true); model.queue.retry(item) }
                }
                .buttonStyle(IconButtonStyle(tint: Brand.pink))
                .help(model.t("settings.update"))
                .disabled(engine.isWorking)
            }
            if item.state == .failed || item.state == .cancelled {
                Button(model.t("downloads.retry"), systemImage: "arrow.clockwise") { model.queue.retry(item) }
                    .buttonStyle(IconButtonStyle(filled: true))
                    .help(model.t("downloads.retry"))
            }
            if item.isActive || item.state == .queued {
                Button(model.t("downloads.cancel"), systemImage: "xmark") { model.queue.cancel(item) }
                    .buttonStyle(IconButtonStyle())
                    .help(model.t("downloads.cancel"))
            }
            if item.isFinished {
                Button(model.t("downloads.remove"), systemImage: "trash") {
                    withAnimation(.snappy(duration: 0.25)) { model.queue.remove(item) }
                }
                .buttonStyle(IconButtonStyle(tint: .secondary))
                .help(model.t("downloads.removeHelp"))
            }
        }
    }
}
