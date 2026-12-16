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
                EmptyPage(icon: "clock.arrow.circlepath", title: model.t("history.title"), text: model.t("history.empty")) {
                    EmptyView()
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(groups, id: \.title) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                FieldTitle(text: group.title).padding(.leading, 6)
                                VStack(spacing: 0) {
                                    ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                                        if index > 0 { Divider().padding(.leading, 88) }
                                        HistoryRow(entry: entry).padding(.horizontal, 14).padding(.vertical, 10)
                                    }
                                }
                                .card(padding: 0)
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

    /// Today, Yesterday, then one group per day.
    private var groups: [(title: String, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        var result: [(title: String, entries: [HistoryEntry])] = []
        for entry in entries {
            let title: String
            if calendar.isDateInToday(entry.date) { title = model.t("history.today") }
            else if calendar.isDateInYesterday(entry.date) { title = model.t("history.yesterday") }
            else { title = entry.date.formatted(date: .long, time: .omitted) }
            if let last = result.indices.last, result[last].title == title { result[last].entries.append(entry) }
            else { result.append((title: title, entries: [entry])) }
        }
        return result
    }
}

struct HistoryRow: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry

    var exists: Bool { !entry.path.isEmpty && FileManager.default.fileExists(atPath: entry.path) }

    /// "December 16, 2026 · Audio · M4A", and a note when the file is gone.
    private var metadata: String {
        var bits = [entry.date.formatted(date: .omitted, time: .shortened), model.presetLabel(entry.format)]
        if entry.status == "done" && !exists { bits.append(model.t("history.missing")) }
        return bits.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Brand.placeholder(for: entry.title))
                    .frame(width: 64, height: 40)
                    .overlay(Image(systemName: entry.format.hasPrefix("audio") ? "music.note" : "play.fill").foregroundStyle(.white))
                Image(systemName: entry.status == "done" ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(.white, entry.status == "done" ? Color.green : Color.red)
                    .offset(x: 5, y: 5)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text(metadata).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 8) {
                if exists {
                    Button(model.t("downloads.showInFinder"), systemImage: "folder") { model.reveal(entry.path) }
                        .buttonStyle(IconButtonStyle()).help(model.t("downloads.showInFinder"))
                    Button(model.t("downloads.open"), systemImage: "play.fill") { model.open(entry.path) }
                        .buttonStyle(IconButtonStyle()).help(model.t("downloads.open"))
                }
                Button(model.t("history.redownload"), systemImage: "arrow.down") {
                    model.pendingURL = entry.url
                    model.page = .download
                }
                .buttonStyle(IconButtonStyle(tint: Brand.pink)).help(model.t("history.redownload"))
            }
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
