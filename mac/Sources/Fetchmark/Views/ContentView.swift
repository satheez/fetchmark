import AppKit
import FetchmarkCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager
    @EnvironmentObject var queue: DownloadQueue

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { Optional(model.page) }, set: { if let p = $0 { model.page = p } })) {
                Section {
                    ForEach(Page.allCases) { page in
                        Label(model.t("nav.\(page.rawValue)"), systemImage: page.icon)
                            .badge(page == .downloads ? queue.activeCount : 0)
                            .tag(page)
                    }
                } header: {
                    HStack(spacing: 8) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 24, height: 24)
                        Text(model.t("app.name")).font(.headline).foregroundStyle(.primary)
                    }
                    .padding(.bottom, 6)
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            Group {
                switch model.page {
                case .download: HomeView()
                case .downloads: DownloadsView()
                case .history: HistoryView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .tint(Brand.pink)
        .navigationTitle(model.t("nav.\(model.page.rawValue)"))
        .sheet(isPresented: Binding(get: { !model.acceptedNotice }, set: { _ in })) {
            NoticeSheet()
                .environmentObject(model)
                .interactiveDismissDisabled()
        }
        .task {
            if let folder = ScreenshotTour.folder {
                await ScreenshotTour.run(into: folder)
            } else if model.acceptedNotice && engine.status == .missing {
                await engine.install()
            }
        }
    }
}

struct NoticeSheet: View {
    @EnvironmentObject var model: AppModel
    @State private var agreed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                Text(model.t("notice.title")).font(.title2.weight(.semibold))
            }
            Text(model.t("notice.text"))
                .fixedSize(horizontal: false, vertical: true)
            Toggle(model.t("notice.agree"), isOn: $agreed)
                .toggleStyle(.checkbox)
            HStack {
                Picker("", selection: $model.language) {
                    Text("English").tag("en")
                    Text("தமிழ்").tag("ta")
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                Button(model.t("notice.continue")) {
                    model.acceptedNotice = true
                    Task { await model.engine.install() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(Brand.pink)
                .disabled(!agreed)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

/// Shown on the Download page until the engine is installed.
struct EngineCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager

    var body: some View {
        switch engine.status {
        case .ready:
            EmptyView()
        case .working(let message, let fraction):
            card {
                Text(message)
                if let fraction { ProgressView(value: fraction) } else { ProgressView().progressViewStyle(.linear) }
            }
        case .failed(let message):
            card {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                Button(model.t("downloads.retry")) { Task { await engine.install() } }
            }
        case .missing:
            card {
                Text(model.t("engine.setupText")).foregroundStyle(.secondary)
                Button(model.t("engine.setup")) { Task { await engine.install() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.pink)
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(model.t("engine.setupTitle"), systemImage: "shippingbox").font(.headline)
            content()
        }
        .card()
    }
}
