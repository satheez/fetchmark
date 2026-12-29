import AppKit
import FetchmarkCore
import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    @State private var search = ""
    @State private var entries: [HistoryEntry] = []
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 20) {
            PageHeader(title: model.t("history.title")) {
                if !entries.isEmpty || !search.isEmpty {
                    OutlinedField(prompt: model.t("history.search"), text: $search, label: model.t("history.search"), icon: "magnifyingglass")
                        .frame(width: 220)
                    Button(model.t("history.clear")) { confirmClear = true }
                        .buttonStyle(PlainButton())
                }
            }
            .pageWidth()
            if entries.isEmpty {
                EmptyPage(icon: "clock", text: model.t(search.isEmpty ? "history.empty" : "history.noMatch")) { EmptyView() }
                    .pageWidth()
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(groups, id: \.title) { group in
                            VStack(alignment: .leading, spacing: 9) {
                                SectionTitle(text: group.title)
                                VStack(spacing: 0) {
                                    ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                                        HistoryRow(entry: entry)
                                            .overlay(alignment: .top) { if index > 0 { Rectangle().fill(Brand.rule).frame(height: 1) } }
                                    }
                                }
                                .padding(.horizontal, 20)
                                .card(padding: 0)
                            }
                        }
                    }
                    .pageWidth()
                    .padding(.bottom, 24)
                }
            }
        }
        .padding(.top, 8)
        .onAppear(perform: reload)
        .onChange(of: search) { _, _ in reload() }
        .onChange(of: model.historyVersion) { _, _ in reload() }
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

    /// "14:05 · Audio · M4A", and a note when it failed or the file is gone.
    private var metadata: String {
        var bits = [entry.date.formatted(date: .omitted, time: .shortened), model.presetLabel(entry.format)]
        if entry.status != "done" { bits.append(model.t("downloads.failed")) }
        else if !exists { bits.append(model.t("history.missing")) }
        return bits.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 16) {
            SiteIcon(url: entry.url, size: 26) { SymbolTile(symbol: entry.format.hasPrefix("audio") ? "music.note" : "film") }
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Brand.text).lineLimit(1)
                Text(metadata).font(.system(size: 13)).monospacedDigit().foregroundStyle(Brand.quietText).lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if exists {
                    Button(model.t("downloads.show")) { model.reveal(entry.path) }.help(model.t("downloads.showInFinder"))
                    Button(model.t("downloads.open")) { model.open(entry.path) }
                }
                Button(model.t("history.redownload"), action: redownload)
            }
            .buttonStyle(PlainButton())
        }
        .padding(.vertical, 13)
        .contextMenu {
            Button(model.t("history.redownload"), action: redownload)
            Button(model.t("history.copyLink")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.url, forType: .string)
            }
        }
    }

    private func redownload() {
        model.pendingURL = entry.url
        model.page = .download
    }
}
