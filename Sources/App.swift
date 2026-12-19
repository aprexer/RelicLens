import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            DataStore.shared.start()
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
