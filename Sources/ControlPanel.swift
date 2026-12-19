import AppKit
import SwiftUI

/// A panel that can take keyboard input (for search boxes) without pulling focus away
/// from the game.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The floating RelicLens window. Control-Option-O (or the ◆ menu) shows and hides it.
/// It floats above the game, including fullscreen, so you can change settings mid-session.
@MainActor
final class ControlPanel {
    static let shared = ControlPanel()
    private var panel: KeyPanel?

    /// On screen and not minimized to the Dock.
    var isVisible: Bool { (panel?.isVisible ?? false) && !(panel?.isMiniaturized ?? false) }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func show() {
        if panel == nil {
            let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 960, height: 620),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                             backing: .buffered, defer: false)
            p.title = "RelicLens"
            p.titlebarAppearsTransparent = true
            p.titleVisibility = .hidden
            p.isFloatingPanel = true
            p.level = aboveFullscreenLevel
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.isMovableByWindowBackground = true
            p.appearance = NSAppearance(named: .darkAqua)
            p.minSize = NSSize(width: 820, height: 520)
            p.contentView = NSHostingView(rootView: AnyView(
                ControlPanelView()
                    .environmentObject(DataStore.shared)
                    .environmentObject(Engine.shared)
            ))
            p.center()
            panel = p
        }
        if panel?.isMiniaturized == true { panel?.deminiaturize(nil) }
        panel?.orderFrontRegardless()
        panel?.makeKey()
    }

    /// Opens the panel on the About tab, where updates are installed.
    func showUpdates() {
        PanelState.shared.tab = .about
        show()
    }
}

/// Which tab the panel shows, shared so the menu can open a specific tab.
@MainActor
final class PanelState: ObservableObject {
    static let shared = PanelState()
    @Published var tab: PanelTab = .overlay
}

enum PanelTab: String, CaseIterable, Identifiable {
    case overlay = "Overlay"
    case relics = "Relics"
    case prices = "Prices"
    case scan = "Last scan"
    case about = "About"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overlay: return "slider.horizontal.3"
        case .relics: return "diamond"
        case .prices: return "chart.line.uptrend.xyaxis"
        case .scan: return "viewfinder"
        case .about: return "info.circle"
        }
    }
}

struct ControlPanelView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var state = PanelState.shared
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "diamond.fill").foregroundStyle(.yellow)
                    Text("RelicLens").font(.title3.bold())
                }
                .padding(.top, 26)
                .padding(.bottom, 12)

                ForEach(PanelTab.allCases) { t in
                    Button {
                        state.tab = t
                    } label: {
                        Label(t.rawValue, systemImage: t.icon)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 8)
                            .background(RoundedRectangle(cornerRadius: 6).fill(state.tab == t ? Color.accentColor.opacity(0.3) : Color.clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                if let r = updater.available {
                    Button {
                        state.tab = .about
                    } label: {
                        Label("Update to \(r.tag)", systemImage: "arrow.down.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.bottom, 6)
                }
                VStack(alignment: .leading, spacing: 3) {
                    StatusDot(ok: !store.relics.isEmpty, text: store.relics.isEmpty ? "No price data" : "Prices loaded")
                    StatusDot(ok: engine.watchStatus.hasPrefix("Watching"), text: engine.watchStatus.hasPrefix("Watching") ? "Watching Warframe" : "Log not found")
                    StatusDot(ok: engine.hasScreenAccess, text: engine.hasScreenAccess ? "Screen access OK" : "No screen access")
                }
                .font(.caption)
                Text("⌃⌥O hides or shows this panel")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
            .frame(width: 180)
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            .background(Color.black.opacity(0.25))

            Divider()

            Group {
                switch state.tab {
                case .overlay: OverlaySettingsView()
                case .relics: RelicsView()
                case .prices: PricesView()
                case .scan: LastScanView()
                case .about: AboutView()
                }
            }
            .padding(.top, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct StatusDot: View {
    let ok: Bool
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 7, height: 7)
            Text(text)
        }
    }
}

struct OverlaySettingsView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var store: DataStore

    var body: some View {
        Form {
            Section("Relic picker") {
                Toggle("Label relics automatically when a relic screen is open", isOn: $engine.liveRelics)
                Picker("Recommend", selection: $engine.pickMode) {
                    ForEach(PickMode.allCases) { Text($0.short).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(engine.pickMode.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Never recommend vaulted relics for cheap runs", isOn: $engine.protectVaulted)
                    .disabled(engine.pickMode != .cheap)
                Toggle("Show odds and prices card for the relic I click on", isOn: $engine.showDetailCard)
                HStack {
                    Text("Check the screen every")
                    Slider(value: $engine.liveInterval, in: 1...5, step: 0.5)
                    Text(String(format: "%.1f s", engine.liveInterval)).monospacedDigit().frame(width: 44)
                }
                Text("Labels: green = cheap to burn, yellow = medium, red = valuable. \"~X plat to crack\" is the higher of the relic's average drop value and its own market price.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Reward screen") {
                Toggle("Show prices automatically when the reward screen appears", isOn: $engine.autoScan)
                Stepper("Keep reward prices on screen for \(Int(engine.overlaySeconds)) seconds",
                        value: $engine.overlaySeconds, in: 5...60, step: 5)
            }
            Section("Hotkeys") {
                LabeledContent("Scan now (rewards or relics)", value: "Control-Option-R")
                LabeledContent("Show/hide this panel", value: "Control-Option-O")
            }
            Section("Status") {
                LabeledContent("Prices", value: store.statusText)
                LabeledContent("Warframe log") {
                    Text(engine.logPathDisplay).textSelection(.enabled).lineLimit(2).font(.caption)
                }
                LabeledContent("Screen Recording", value: engine.hasScreenAccess ? "Allowed" : "Not allowed")
                HStack {
                    Button("Refresh prices") { Task { await store.refresh() } }
                    Button("Find EE.log again") { engine.restartWatcher() }
                    Button("Privacy settings") { engine.openPrivacySettings() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AboutView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("RelicLens").font(.largeTitle.bold())
            Text("Free, open-source relic helper for Warframe on Mac.")
            Text("Fair play").font(.headline)
            Text("RelicLens only reads Warframe's EE.log text file and takes screenshots, the same way WFInfo works on Windows. It never touches the game's memory, never injects anything and never presses keys for you.")
                .fixedSize(horizontal: false, vertical: true)
            Text("Data").font(.headline)
            Text("Prices and relic tables come from WFInfo's public feeds (Warframe Community Developers), using warframe.market averages.")
                .fixedSize(horizontal: false, vertical: true)
            Link("github.com/Aprexer/RelicLens", destination: URL(string: "https://github.com/Aprexer/RelicLens")!)
            Text("© 2026 Aprexer · GPL-3.0 · Not affiliated with Digital Extremes.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            UpdatesBox()
            Spacer()
        }
        .padding(20)
    }
}

struct UpdatesBox: View {
    @ObservedObject private var updater = Updater.shared

    private var statusText: String {
        switch updater.phase {
        case .idle: return "Not checked yet."
        case .checking: return "Checking GitHub…"
        case .noReleases: return "No releases have been published on GitHub yet."
        case .upToDate:
            let t = updater.lastChecked.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short) } ?? ""
            return "You're up to date (checked \(t))."
        case .available:
            return "Update downloads the new version from GitHub, installs it and restarts RelicLens. Your settings are kept."
        case .working(let s), .failed(let s): return s
        }
    }

    private var isError: Bool {
        if case .failed = updater.phase { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Updates").font(.headline)
            HStack(spacing: 6) {
                Text("You have version \(updater.currentVersion).")
                if let r = updater.available {
                    Text("\(r.title) is available.").bold().foregroundStyle(.yellow)
                }
            }
            Text(statusText)
                .font(.caption)
                .foregroundStyle(isError ? Color.orange : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let r = updater.available, !r.notes.isEmpty {
                ScrollView {
                    Text(r.notes)
                        .font(.caption)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
            }
            HStack {
                if let r = updater.available {
                    Button("Update to \(r.tag)") { updater.install() }
                        .buttonStyle(.borderedProminent)
                        .disabled(updater.isBusy)
                    Button("Release notes on GitHub") { updater.openReleasePage() }
                }
                Button("Check now") { Task { await updater.check() } }
                    .disabled(updater.isBusy)
            }
            Toggle("Check for updates automatically", isOn: $updater.autoCheck)
        }
    }
}
