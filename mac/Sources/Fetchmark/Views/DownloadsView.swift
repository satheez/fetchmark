import FetchmarkCore
import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var queue: DownloadQueue

    var body: some View {
        Group {
            if queue.items.isEmpty {
                ContentUnavailableView(model.t("downloads.title"), systemImage: "arrow.down.circle",
                                       description: Text(model.t("downloads.empty")))
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(queue.items) { item in
                            DownloadRow(item: item).card(padding: 14)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                }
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
}

struct DownloadRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager
    @ObservedObject var item: DownloadItem

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Thumbnail(url: item.thumbnail, seed: item.title, width: 144)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(item.title).font(.headline).lineLimit(1)
                    Spacer(minLength: 8)
                    stateLabel
                }
                Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                progress.frame(height: 8)
                Text(item.error ?? (item.detail.isEmpty ? " " : item.detail))
                    .font(.caption)
                    .foregroundStyle(item.error == nil ? Color.secondary : Color.red)
                    .monospacedDigit()
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 81, alignment: .leading)
            buttons.frame(width: 120, alignment: .trailing)
        }
    }

    /// The same height on every row, so the rows line up whatever their state.
    @ViewBuilder private var progress: some View {
        switch item.state {
        case .downloading: ProgressView(value: item.fraction ?? 0).tint(Brand.pink)
        case .starting, .processing: ProgressView().progressViewStyle(.linear).tint(Brand.pink)
        case .queued: Capsule().fill(Color.primary.opacity(0.08)).frame(height: 5)
        default: Color.clear
        }
    }

    /// "Video · 1080p · MKV · Subtitles · 1:30–2:00".
    private var summary: String {
        let r = item.request
        var bits = [model.presetLabel(item.preset.id)]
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
        HStack(spacing: 6) {
            if item.state == .done, let path = item.filePath {
                Button(model.t("downloads.open")) { model.open(path) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .tint(Brand.pink)
                Button(model.t("downloads.showInFinder"), systemImage: "folder") { model.reveal(path) }
                    .labelStyle(.iconOnly)
                    .help(model.t("downloads.showInFinder"))
            }
            if item.state == .failed && item.errorKind == "engineOutdated" {
                Button(model.t("settings.update")) { Task { await engine.install(update: true); model.queue.retry(item) } }
                    .disabled(engine.isWorking)
            }
            if item.state == .failed || item.state == .cancelled {
                Button(model.t("downloads.retry"), systemImage: "arrow.clockwise") { model.queue.retry(item) }
            }
            if item.isActive || item.state == .queued {
                Button(model.t("downloads.cancel"), systemImage: "xmark") { model.queue.cancel(item) }
                    .labelStyle(.iconOnly)
                    .help(model.t("downloads.cancel"))
            }
        }
    }
}
