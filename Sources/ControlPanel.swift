// Floating control panel (⌃⌥O) sitting above fullscreen games, with tabs covering
// Overlay settings, Relics, Prices, Inventory & Sets, Market, Trades & Stats, Rivens,
// Foundry & Mastery, Last scan, and About/Updates.

import AppKit
import SwiftUI

/// A panel that can take keyboard input (for search boxes) without pulling focus away
/// from the game.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The floating RelicLens window. Control-Option-O (or the ◆ menu) shows and hides it.
@MainActor
final class ControlPanel {
    static let shared = ControlPanel()
    private var panel: KeyPanel?

    var isVisible: Bool { (panel?.isVisible ?? false) && !(panel?.isMiniaturized ?? false) }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func show() {
        if panel == nil {
            let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 660),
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
            p.minSize = NSSize(width: 880, height: 540)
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

    func showUpdates() {
        PanelState.shared.tab = .about
        show()
    }

    func openMarketListing(for itemName: String) {
        PanelState.shared.prefilledListingItem = itemName
        PanelState.shared.tab = .market
        show()
    }
}

/// Which tab the panel shows, shared so menus and cross-tab actions can navigate cleanly.
@MainActor
final class PanelState: ObservableObject {
    static let shared = PanelState()
    @Published var tab: PanelTab = .overlay
    @Published var prefilledListingItem: String?
}

enum PanelTab: String, CaseIterable, Identifiable {
    case overlay = "Overlay"
    case foundry = "Mastery & Primes"
    case relics = "Relics"
    case prices = "Prices"
    case inventory = "Inventory & Sets"
    case market = "Market"
    case trades = "Trades & Stats"
    case rivens = "Rivens"
    case scan = "Last scan"
    case about = "About"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overlay: return "slider.horizontal.3"
        case .foundry: return "crown"
        case .relics: return "diamond"
        case .prices: return "chart.line.uptrend.xyaxis"
        case .inventory: return "shippingbox"
        case .market: return "cart"
        case .trades: return "arrow.left.arrow.right"
        case .rivens: return "sparkles"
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
    @ObservedObject private var trades = TradeStore.shared
    @ObservedObject private var market = MarketStore.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "diamond.fill").foregroundStyle(.yellow)
                    Text("RelicLens").font(.title3.bold())
                }
                .padding(.top, 26)
                .padding(.bottom, 10)

                ForEach(PanelTab.allCases) { t in
                    Button {
                        state.tab = t
                    } label: {
                        HStack(spacing: 6) {
                            Label(t.rawValue, systemImage: t.icon)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            let tradeActionsWaiting = trades.pendingConfirmations.count + trades.unconfirmedTrades.count
                            if t == .trades && tradeActionsWaiting > 0 {
                                Text("\(tradeActionsWaiting)")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.orange))
                                    .foregroundStyle(.black)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 5)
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
                    if let prof = market.profile {
                        StatusDot(ok: true, text: "WFM: \(prof.ingameName)")
                    }
                }
                .font(.caption)
                Text("⌃⌥O hides or shows this panel")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
            .frame(width: 192)
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
            .background(Color.black.opacity(0.25))

            Divider()

            Group {
                switch state.tab {
                case .overlay: OverlaySettingsView()
                case .relics: RelicsView()
                case .prices: PricesView()
                case .inventory: InventoryAndSetsView()
                case .market: MarketAccountView()
                case .trades: TradesAndStatsView()
                case .rivens: RivensView()
                case .foundry: FoundryMasteryView()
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
            Text(text).lineLimit(1)
        }
    }
}

struct OverlaySettingsView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var store: DataStore

    var body: some View {
        Form {
            Section("Relic picker & Ducat mode") {
                Toggle("Label relics automatically when a relic screen is open", isOn: $engine.liveRelics)
                Picker("Recommend", selection: $engine.pickMode) {
                    ForEach(PickMode.allCases) { Text($0.short).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(engine.pickMode.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Never recommend vaulted relics for cheap or ducat runs", isOn: $engine.protectVaulted)
                    .disabled(engine.pickMode == .best)
                if engine.pickMode == .ducats {
                    Stepper("Warn in Ducat mode when an item sells for ≥ \(Int(engine.ducatPlatWarn)) plat",
                            value: $engine.ducatPlatWarn, in: 10...100, step: 5)
                }
                Toggle("Show odds, prices and where-to-farm card for the relic I click on", isOn: $engine.showDetailCard)
                Toggle("Show ranked owned-relic recommendations list on relic screen", isOn: $engine.showRelicRecommendations)
                HStack {
                    Text("Check the screen every")
                    Slider(value: $engine.liveInterval, in: 1...5, step: 0.5)
                    Text(String(format: "%.1f s", engine.liveInterval)).monospacedDigit().frame(width: 44)
                }
            }

            Section("Reward screen & picked rewards") {
                Toggle("Show prices automatically when the reward screen appears", isOn: $engine.autoScan)
                Stepper("Keep reward prices on screen for \(Int(engine.overlaySeconds)) seconds",
                        value: $engine.overlaySeconds, in: 5...60, step: 5)
                Toggle("Record rewards picked from fissures", isOn: $engine.countPickedRewards)
                if engine.countPickedRewards {
                    TextField("Your Warframe in-game name (matches squad selection tag)", text: $engine.playerIGN)
                    Toggle("Automatically +1 confirmed fissure picks into Inventory", isOn: $engine.autoAddPickedToInventory)
                }
            }

            Section("Trades, currency & game language") {
                Picker("Warframe game language", selection: $engine.gameLanguage) {
                    ForEach(GameLanguage.allCases) { lang in
                        Text(lang.label).tag(lang)
                    }
                }
                Toggle("Track Credits & Platinum counters from menu scans", isOn: $engine.trackCurrency)
                Toggle("Detect trade confirmation screens while Warframe is in front", isOn: $engine.detectTrades)
                Toggle("Save a local screenshot of detected trades (never uploaded)", isOn: $engine.keepTradeProofs)
                if engine.keepTradeProofs {
                    Stepper("Keep local trade screenshots for \(engine.tradeProofRetentionDays) days",
                            value: $engine.tradeProofRetentionDays, in: 1...90, step: 7)
                }
            }

            Section("Status HUD & Hotkeys") {
                Toggle("Show top status HUD bar over Warframe (live status + keybinds)", isOn: $engine.showStatusHUD)
                LabeledContent("Scan now (rewards, relics, rivens, trades or inventory)", value: "Control-Option-R")
                LabeledContent("Show/hide this panel", value: "Control-Option-O")
                LabeledContent("Show/hide top status HUD bar", value: "Control-Option-H")
            }

            Section("Status") {
                LabeledContent("Prices", value: store.statusText)
                LabeledContent("Drop tables", value: store.dropsStatusText)
                LabeledContent("Warframe log") {
                    Text(engine.logPathDisplay).textSelection(.enabled).lineLimit(2).font(.caption)
                }
                LabeledContent("Screen Recording", value: engine.hasScreenAccess ? "Allowed" : "Not allowed")
                HStack {
                    Button("Refresh prices & drops") {
                        Task {
                            await store.refresh()
                            await store.refreshDropTables()
                        }
                    }
                    Button("Find EE.log again") { engine.restartWatcher() }
                    Button("Privacy settings") { engine.openPrivacySettings() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AboutView: View {
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared
    @State private var confirmResetMastery = false
    @State private var confirmResetInventory = false
    @State private var confirmResetAll = false
    @State private var resetMessage = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("RelicLens").font(.largeTitle.bold())
                Text("Free, open-source relic, inventory, market and riven helper for Warframe on Mac.")
                Text("Fair play").font(.headline)
                Text("RelicLens only reads Warframe's EE.log text file and takes screenshots, the same way WFInfo works on Windows. It never touches the game's memory, never calls private DE APIs, never injects anything and never presses keys for you.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Data").font(.headline)
                Text("Prices and relic tables come from WFInfo's public feeds and WFCD's drop/equipment tables (Warframe Community Developers). Live orders, listings and riven auctions come from warframe.market's public API.")
                    .fixedSize(horizontal: false, vertical: true)
                Link("github.com/aprexer/RelicLens", destination: URL(string: "https://github.com/aprexer/RelicLens")!)
                Text("© 2026 aprexer · GPL-3.0 · Not affiliated with Digital Extremes or warframe.market.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Reset local data").font(.headline)
                    Text("Clear scanned Profile Mastery or Prime Inventory data if an earlier scan captured incorrect items. Your settings, price cache, and trade history are kept.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Reset Mastery & Profile (\(foundry.mastered.count))", role: .destructive) {
                            confirmResetMastery = true
                        }
                        .disabled(foundry.mastered.isEmpty && foundry.partialRanks.isEmpty && foundry.overrideTotalXP == nil && foundry.bonusMasteryXP == 0)

                        Button("Reset Scanned Inventory (\(inventory.counts.count))", role: .destructive) {
                            confirmResetInventory = true
                        }
                        .disabled(inventory.counts.isEmpty)

                        Button("Reset Both", role: .destructive) {
                            confirmResetAll = true
                        }
                        .disabled(foundry.mastered.isEmpty && foundry.partialRanks.isEmpty && foundry.overrideTotalXP == nil && foundry.bonusMasteryXP == 0 && inventory.counts.isEmpty)
                    }
                    if !resetMessage.isEmpty {
                        Text(resetMessage)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                Divider()
                UpdatesBox()
            }
            .padding(20)
        }
        .alert("Reset Mastery & Profile data?", isPresented: $confirmResetMastery) {
            Button("Reset Mastery & Profile", role: .destructive) {
                foundry.clearAllMastery()
                resetMessage = "Mastery & Profile progress cleared. Ready for a fresh scan."
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears all \(foundry.mastered.count) mastered items, partial ranks, and synced Mastery Rank XP.")
        }
        .alert("Reset Scanned Prime Inventory?", isPresented: $confirmResetInventory) {
            Button("Reset Inventory", role: .destructive) {
                inventory.clearAll()
                resetMessage = "Scanned Prime Inventory cleared."
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears all \(inventory.counts.count) scanned Prime parts and relics from RelicLens.")
        }
        .alert("Reset all scanned Mastery & Inventory data?", isPresented: $confirmResetAll) {
            Button("Reset Both", role: .destructive) {
                foundry.clearAllMastery()
                inventory.clearAll()
                resetMessage = "Mastery, Profile, and Scanned Inventory data cleared."
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears all mastered items, partial ranks, synced MR XP, and scanned Prime inventory counts. Settings and trade history are kept.")
        }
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
