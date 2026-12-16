import AppKit
import FetchmarkCore
import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    @State private var search = ""
    @State private var entries: [HistoryEntry] = []
    @State private var confirmClear = false

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView(model.t("history.title"), systemImage: "clock.arrow.circlepath",
                                       description: Text(model.t("history.empty")))
            } else {
                List(entries) { entry in HistoryRow(entry: entry) }
            }
        }
        .searchable(text: $search, prompt: model.t("history.search"))
        .onAppear(perform: reload)
        .onChange(of: search) { _, _ in reload() }
        .onChange(of: model.historyVersion) { _, _ in reload() }
        .toolbar {
            ToolbarItem {
                Button(model.t("history.clear"), systemImage: "trash") { confirmClear = true }
                    .disabled(entries.isEmpty && search.isEmpty)
                    .help(model.t("history.clear"))
            }
        }
        .confirmationDialog(model.t("history.clear"), isPresented: $confirmClear) {
            Button(model.t("history.clear"), role: .destructive) {
                try? model.history?.clear()
                model.historyVersion += 1
            }
            Button(model.t("common.cancel"), role: .cancel) {}
        }
    }

    private func reload() { entries = model.history?.search(search) ?? [] }
}

struct HistoryRow: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry

    var exists: Bool { !entry.path.isEmpty && FileManager.default.fileExists(atPath: entry.path) }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.status == "done" ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(entry.status == "done" ? .green : .red)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).lineLimit(1)
                HStack(spacing: 6) {
                    Text(entry.date, style: .date)
                    Text("·")
                    Text(model.presetLabel(entry.format))
                    if entry.status == "done" && !exists { Text("· " + model.t("history.missing")) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if exists {
                Button(model.t("downloads.open")) { model.open(entry.path) }
                Button(model.t("downloads.showInFinder"), systemImage: "folder") { model.reveal(entry.path) }
                    .labelStyle(.iconOnly).help(model.t("downloads.showInFinder"))
            }
            Button(model.t("history.redownload"), systemImage: "arrow.down.circle") {
                model.pendingURL = entry.url
                model.page = .download
            }
            .labelStyle(.iconOnly).help(model.t("history.redownload"))
        }
        .contextMenu {
            Button(model.t("history.redownload")) { model.pendingURL = entry.url; model.page = .download }
            Button(model.t("history.copyLink")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.url, forType: .string)
            }
        }
    }
}
