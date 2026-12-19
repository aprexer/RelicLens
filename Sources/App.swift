import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            DataStore.shared.start()
            Engine.shared.start()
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

        Window("RelicLens", id: "main") {
            MainView()
                .environmentObject(store)
                .environmentObject(engine)
        }
        .defaultSize(width: 900, height: 600)
    }
}
