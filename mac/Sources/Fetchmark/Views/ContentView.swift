import AppKit
import FetchmarkCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: EngineManager
    @EnvironmentObject var queue: DownloadQueue

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 212)
                .background(Brand.sidebar.ignoresSafeArea())
            Group {
                switch model.page {
                case .download: HomeView()
                case .downloads: DownloadsView()
                case .history: HistoryView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Brand.window.ignoresSafeArea())
        .foregroundStyle(Brand.text)
        .tint(Brand.primary)
        // The colours are light ones, whatever the Mac uses.
        .preferredColorScheme(.light)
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
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 11) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                Text(model.t("app.name")).font(.system(size: 16, weight: .semibold)).foregroundStyle(Brand.text)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 18)

            ForEach(Page.allCases) { page in item(page) }

            Spacer()

            if queue.activeCount > 0 {
                activity
            } else if queue.pausedCount > 0 {
                paused
            }
            HStack(spacing: 7) {
                Circle().fill(engine.isReady ? Brand.secondary : Brand.danger).frame(width: 7, height: 7)
                Text(engine.isReady ? "yt-dlp \(engine.ytdlpVersion ?? "")" : model.t("engine.setupTitle"))
                    .font(.system(size: 12)).foregroundStyle(Brand.quietText).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 18)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func item(_ page: Page) -> some View {
        let on = model.page == page
        return Button {
            model.page = page
        } label: {
            HStack(spacing: 11) {
                Image(systemName: page.icon).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(on ? Brand.primary : Brand.softText)
                    .frame(width: 18)
                Text(model.t("nav.\(page.rawValue)")).font(.system(size: 14, weight: on ? .semibold : .medium)).lineLimit(1)
                Spacer(minLength: 4)
                if page == .downloads && queue.openCount > 0 {
                    Text("\(queue.openCount)").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(Brand.softText)
                }
            }
            .foregroundStyle(on ? Brand.text : Brand.softText)
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(on ? Brand.card : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Nothing is running, but some downloads can be carried on.
    private var paused: some View {
        Button { model.page = .downloads } label: {
            HStack(spacing: 8) {
                Image(systemName: "pause.fill").font(.system(size: 11)).foregroundStyle(Brand.secondary)
                Text("\(model.t("downloads.paused")) · \(queue.pausedCount)").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Brand.secondaryText)
            .padding(.horizontal, 12)
            .frame(height: 34)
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
                Text("\(model.t("downloads.downloading")) · \(running.count)").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Brand.text).lineLimit(1)
                ProgressBar(fraction: overall)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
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
            Text(model.t("notice.title")).font(.system(size: 19, weight: .semibold))
            Text(model.t("notice.text"))
                .font(.system(size: 14))
                .fixedSize(horizontal: false, vertical: true)
            Toggle(model.t("notice.agree"), isOn: $agreed)
                .toggleStyle(.checkbox)
            HStack {
                Dropdown(items: [DropdownItem(value: "en", title: "English"), DropdownItem(value: "ta", title: "தமிழ்")],
                         selection: $model.language, label: model.t("settings.language"))
                    .frame(width: 130)
                Spacer()
                Button(model.t("notice.continue")) {
                    model.acceptedNotice = true
                    Task { await model.engine.install() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!agreed)
            }
        }
        .foregroundStyle(Brand.text)
        .tint(Brand.primary)
        .padding(24)
        .frame(width: 460)
        .background(Brand.card)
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
                Text(message).foregroundStyle(Brand.quietText)
                ProgressBar(fraction: fraction)
            }
        case .failed(let message):
            card {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.danger)
                    .fixedSize(horizontal: false, vertical: true)
                Button(model.t("downloads.retry")) { Task { await engine.install() } }
                    .buttonStyle(PrimaryButtonStyle())
            }
        case .missing:
            card {
                Text(model.t("engine.setupText")).foregroundStyle(Brand.quietText)
                    .fixedSize(horizontal: false, vertical: true)
                Button(model.t("engine.setup")) { Task { await engine.install() } }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: model.t("engine.setupTitle"))
            content()
        }
        .font(.system(size: 14))
        .card()
    }
}
