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
                List(queue.items) { item in
                    DownloadRow(item: item)
                        .padding(.vertical, 4)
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
        HStack(alignment: .center, spacing: 12) {
            Thumbnail(url: item.thumbnail, width: 96)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).font(.headline).lineLimit(1)
                Text(model.t(item.preset.label)).font(.caption).foregroundStyle(.secondary)
                if item.isActive || item.state == .queued {
                    if let f = item.fraction, item.state != .processing { ProgressView(value: f) } else { ProgressView().progressViewStyle(.linear) }
                }
                HStack(spacing: 6) {
                    stateLabel
                    if !item.detail.isEmpty { Text("· " + item.detail).foregroundStyle(.secondary).monospacedDigit() }
                }
                .font(.caption)
                if let error = item.error {
                    Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            buttons
        }
    }

    @ViewBuilder private var stateLabel: some View {
        switch item.state {
        case .queued: Label(model.t("downloads.queued"), systemImage: "hourglass")
        case .starting: Label(model.t("downloads.starting"), systemImage: "hourglass")
        case .downloading:
            Label(model.t("downloads.downloading") + (item.fraction.map { " \(Int($0 * 100))%" } ?? ""), systemImage: "arrow.down")
        case .processing: Label(model.t("downloads.processing"), systemImage: "gearshape.2")
        case .done: Label(model.t("downloads.done"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Label(model.t("downloads.failed"), systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        case .cancelled: Label(model.t("downloads.cancelled"), systemImage: "xmark.circle").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 6) {
            if item.state == .done, let path = item.filePath {
                Button(model.t("downloads.open")) { model.open(path) }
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
