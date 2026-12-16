import AppKit
import FetchmarkCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager
    @EnvironmentObject var queue: DownloadQueue

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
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
            .background(AmbientBackground())
            .toolbarBackground(.hidden, for: .windowToolbar)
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

/// The app's name, the pages, and how the downloads and the engine are doing.
struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager
    @EnvironmentObject var queue: DownloadQueue

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 30, height: 30)
                    .shadow(color: Brand.pink.opacity(0.3), radius: 4, y: 2)
                Text(model.t("app.name")).font(.system(size: 16, weight: .bold, design: .rounded))
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 14)

            ForEach(Page.allCases) { page in item(page) }

            Spacer()

            if queue.activeCount > 0 {
                activity
            }
            HStack(spacing: 6) {
                Circle().fill(engine.isReady ? Color.green : Color.orange).frame(width: 7, height: 7)
                Text(engine.isReady ? "yt-dlp \(engine.ytdlpVersion ?? "")" : model.t("engine.setupTitle"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func item(_ page: Page) -> some View {
        let on = model.page == page
        return Button {
            model.page = page
        } label: {
            HStack(spacing: 10) {
                Image(systemName: page.icon).font(.system(size: 14, weight: .semibold)).frame(width: 20)
                Text(model.t("nav.\(page.rawValue)")).font(.system(size: 13, weight: on ? .semibold : .medium))
                Spacer(minLength: 4)
                if page == .downloads && queue.activeCount > 0 {
                    Text("\(queue.activeCount)")
                        .font(.caption.weight(.bold)).monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(on ? Color.white.opacity(0.25) : Brand.pink.opacity(0.15)))
                        .foregroundStyle(on ? Color.white : Brand.pink)
                }
            }
            .foregroundStyle(on ? Color.white : Color.primary.opacity(0.85))
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Brand.gradient)
                        .shadow(color: Brand.pink.opacity(0.3), radius: 6, y: 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// How far the running downloads have got, all together.
    private var activity: some View {
        let running = queue.items.filter(\.isActive)
        let fractions = running.compactMap(\.fraction)
        let overall = fractions.isEmpty ? nil : fractions.reduce(0, +) / Double(running.count)
        return Button { model.page = .downloads } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Brand.pink)
                    Text("\(model.t("downloads.downloading")) · \(running.count)").font(.caption.weight(.semibold))
                }
                GradientProgress(fraction: overall)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                .buttonStyle(GradientButtonStyle())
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
                GradientProgress(fraction: fraction)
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
                    .buttonStyle(GradientButtonStyle())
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
