// Entry point: menu bar extra (◆), app delegate, OAuth callback handling, and store startup.

import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            DataStore.shared.start()
            AlertStore.shared.start()
            MarketStore.shared.start()
            RivenStore.shared.start()
            FoundryStore.shared.start()
            Engine.shared.start()
            Updater.shared.start()
            ControlPanel.shared.show()
        }
    }

    /// Double-clicking RelicLens.app while it's already running brings the panel back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in ControlPanel.shared.show() }
        return true
    }

    /// Handles `reliclens://oauth/callback?code=...&state=...` when OAuth sign-in finishes.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == "reliclens" {
            guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let code = comps.queryItems?.first(where: { $0.name == "code" })?.value else { continue }
            let state = comps.queryItems?.first(where: { $0.name == "state" })?.value
            Task { @MainActor in
                PanelState.shared.tab = .market
                ControlPanel.shared.show()
                await MarketStore.shared.finishOAuthCallback(code: code, state: state)
            }
        }
    }
}

@main
struct RelicLensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store = DataStore.shared
    @StateObject private var engine = Engine.shared

    var body: some Scene {
        MenuBarExtra("RelicLens", systemImage: "diamond.fill") {
            MenuContent()
                .environmentObject(store)
                .environmentObject(engine)
        }
    }
}
