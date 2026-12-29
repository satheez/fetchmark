import AppKit
import SwiftUI

/// `Fetchmark --self-test <folder>` checks the engine without a window (the GitHub build runs it).
/// Otherwise the app starts normally.
@main
enum Main {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--self-test") {
            let folder = i + 1 < args.count ? args[i + 1] : NSTemporaryDirectory() + "fetchmark-self-test"
            SelfTest.start(folder: URL(fileURLWithPath: folder, isDirectory: true))
            dispatchMain()
        }
        FetchmarkApp.main()
    }
}

struct FetchmarkApp: App {
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        WindowGroup("Fetchmark", id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.engine)
                .environmentObject(model.queue)
                .environmentObject(model.icons)
                .frame(minWidth: 820, minHeight: 540)
        }
        // The sidebar runs up to the top of the window, under the close button.
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button(model.t("nav.settings") + "…") { model.page = .settings }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
