// Control panel views for Phases 2–6:
//  - Inventory & Prime Set Manager
//  - warframe.market Account & One-Click Listings
//  - Trade History, Pending Sale Confirmations, Currency Chart & Free Analytics
//  - Riven Grader, Reroll Comparator, Live Auctions & Sniper
//  - Foundry Crafting Trees & Mastery Helper

import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Phase 2: Inventory & Set Manager

struct InventoryAndSetsView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var inventory = InventoryStore.shared
    @State private var subTab = 0

    var body: some View {
        let totals = inventory.totals(using: store)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("", selection: $subTab) {
                    Text("Inventory (\(totals.distinctItems))").tag(0)
                    Text("Set Manager (\(totals.completeSetsCount) ready)").tag(1)
                    Text("Fissure Picks (\(inventory.recentPicks.count))").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 440)

                Spacer()
                Text("Sellable: ~\(fmtPlat(totals.totalPlat)) · \(totals.totalDucats) ducats")
                    .font(.callout.bold())
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
            }
            .padding(.horizontal, 10)

            Divider()

            switch subTab {
            case 0: InventoryGridTab()
            case 1: SetManagerTab()
            default: FissurePicksTab()
            }
        }
        .padding(.top, 4)
    }
}

private struct InventoryGridTab: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var inventory = InventoryStore.shared
    @State private var query = ""
    @State private var addItemQuery = ""
    @State private var statusBanner: String?

    private var ownedRows: [(name: String, count: Int, plat: Double, ducats: Int, vaulted: Bool)] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return inventory.counts.compactMap { name, count -> (String, Int, Double, Int, Bool)? in
            guard count > 0 else { return nil }
            if !q.isEmpty && !name.lowercased().contains(q) { return nil }
            let p = store.priceMap[name]?.plat ?? store.items[name]?.plat ?? 0
            let d = store.items[name]?.ducats ?? 0
            let v = store.items[name]?.vaulted ?? false
            return (name, count, p, d, v)
        }
        .sorted { ($0.2 * Double($0.1)) > ($1.2 * Double($1.1)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("Scan Inventory Page (Merge)") {
                    engine.scanInventoryPage(replaceExisting: false)
                }
                .buttonStyle(.borderedProminent)
                Button("New Scan (Replace All)") {
                    engine.scanInventoryPage(replaceExisting: true)
                }
                Spacer()
                Button("Copy CSV") {
                    copyToClipboard(inventory.exportCSV(using: store))
                    statusBanner = "Copied inventory CSV to clipboard."
                }
                Button("Paste CSV") {
                    if let clip = NSPasteboard.general.string(forType: .string) {
                        let n = inventory.importCSV(clip, replaceExisting: false)
                        statusBanner = "Imported \(n) rows from clipboard CSV."
                    }
                }
                if !inventory.counts.isEmpty {
                    Button("Clear", role: .destructive) { inventory.clearAll() }
                }
            }

            Text("Open Equipment → Inventory → Prime Parts in Warframe and click 'Scan Inventory Page' once per page as you scroll. RelicLens never clicks or scrolls the game for you.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let statusBanner {
                Text(statusBanner).font(.caption).foregroundStyle(.green)
            }

            HStack {
                TextField("Filter owned items…", text: $query)
                    .textFieldStyle(.roundedBorder)
                Menu("Add item manually…") {
                    ForEach(store.searchPrices(addItemQuery).prefix(30)) { row in
                        Button(row.name) { inventory.adjustCount(by: 1, for: row.name) }
                    }
                }
                .frame(width: 170)
            }

            if ownedRows.isEmpty {
                Text("No inventory items recorded yet. Scan a Prime Parts page in Warframe or add items above.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(ownedRows, id: \.name) { r in
                        HStack(spacing: 10) {
                            Text(r.name).font(.callout.bold())
                            if r.vaulted { Badge("VAULTED", .orange) }
                            Spacer()
                            Text("\(fmtPlat(r.plat)) ea")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            Text(r.ducats > 0 ? "\(r.ducats)d" : "")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                .frame(width: 38, alignment: .trailing)
                            HStack(spacing: 4) {
                                Button("–") { inventory.adjustCount(by: -1, for: r.name) }
                                    .controlSize(.small)
                                Text("×\(r.count)")
                                    .font(.callout.bold())
                                    .monospacedDigit()
                                    .frame(width: 38, alignment: .center)
                                Button("+") { inventory.adjustCount(by: 1, for: r.name) }
                                    .controlSize(.small)
                            }
                            Button("List…") {
                                ControlPanel.shared.openMarketListing(for: r.name)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
}

private struct SetManagerTab: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var inventory = InventoryStore.shared
    @State private var filterMode = 0 // 0: Near/Ready, 1: Ready only, 2: All 164 sets
    @State private var query = ""
    @State private var selectedSetID: String?

    private var filteredSets: [SetProgress] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let all = inventory.allSetProgress(using: store).filter { p in
            if !q.isEmpty && !p.primeSet.id.lowercased().contains(q) { return false }
            if filterMode == 1 { return p.completeSetsCount > 0 }
            if filterMode == 0 { return p.completeSetsCount > 0 || p.ownedUnitsTowardNext > 0 }
            return true
        }
        return all.sorted {
            if $0.completeSetsCount != $1.completeSetsCount { return $0.completeSetsCount > $1.completeSetsCount }
            if abs($0.completionFraction - $1.completionFraction) > 0.001 { return $0.completionFraction > $1.completionFraction }
            return ($0.setPlat ?? 0) > ($1.setPlat ?? 0)
        }
    }

    var body: some View {
        let sets = filteredSets
        HSplitView {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("Search Prime set (e.g. Ash Prime)", text: $query)
                        .textFieldStyle(.roundedBorder)
                    Picker("", selection: $filterMode) {
                        Text("In progress").tag(0)
                        Text("Complete").tag(1)
                        Text("All sets").tag(2)
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }
                if sets.isEmpty {
                    Text(filterMode == 2 ? "No Prime sets loaded yet." : "No matching sets in your scanned inventory yet. Switch to 'All sets' to browse every Prime set.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(sets, selection: $selectedSetID) { s in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(s.primeSet.id).bold()
                                    if s.primeSet.vaulted { Badge("VAULTED", .orange) }
                                    if s.completeSetsCount > 0 {
                                        Badge("\(s.completeSetsCount)× COMPLETE", .green)
                                    }
                                }
                                Text("\(s.ownedUnitsTowardNext)/\(s.totalRequiredUnits) toward next · \(s.sellAdvice)")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(fmtPlat(s.setPlat))
                                .monospacedDigit()
                                .foregroundStyle(.yellow)
                        }
                    }
                }
            }
            .frame(minWidth: 340)

            Group {
                if let id = selectedSetID, let s = sets.first(where: { $0.id == id }) {
                    SetDetailPane(progress: s)
                } else {
                    Text("Pick a Prime set to compare Set price vs Parts and see relics for missing pieces")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 380)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
}

private struct SetDetailPane: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var inventory = InventoryStore.shared
    let progress: SetProgress

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(progress.primeSet.setMarketName).font(.title3.bold())
                    if progress.primeSet.vaulted { Badge("VAULTED", .orange) }
                    Spacer()
                    Button("List Set…") {
                        ControlPanel.shared.openMarketListing(for: progress.primeSet.setMarketName)
                    }
                    .buttonStyle(.borderedProminent)
                }

                HStack(spacing: 18) {
                    VStack(alignment: .leading) {
                        Text("Set price").font(.caption).foregroundStyle(.secondary)
                        Text(fmtPlat(progress.setPlat)).font(.headline).foregroundStyle(.yellow)
                    }
                    VStack(alignment: .leading) {
                        Text("Parts sum").font(.caption).foregroundStyle(.secondary)
                        Text(fmtPlat(progress.partsPlatSum)).font(.headline)
                    }
                    VStack(alignment: .leading) {
                        Text("Verdict").font(.caption).foregroundStyle(.secondary)
                        Text(progress.sellAdvice).font(.headline).foregroundStyle(.green)
                    }
                }

                Divider()
                Text("Required parts").font(.subheadline.bold())
                ForEach(progress.primeSet.parts, id: \.name) { part in
                    let have = inventory.ownedCount(for: part.name)
                    let unitPlat = store.priceMap[part.name]?.plat ?? store.items[part.name]?.plat
                    let relics = store.relicsDropping(part.name)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Image(systemName: have >= part.requiredCount ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(have >= part.requiredCount ? .green : .orange)
                            Text(part.name).font(.callout.bold())
                            Spacer()
                            Text("\(have)/\(part.requiredCount)")
                                .monospacedDigit()
                                .foregroundStyle(have >= part.requiredCount ? .green : .primary)
                            Text(fmtPlat(unitPlat)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            Button("+") { inventory.adjustCount(by: 1, for: part.name) }.controlSize(.mini)
                        }
                        if have < part.requiredCount, !relics.isEmpty {
                            let tags = relics.prefix(5).map { "\($0.relic.id) (\($0.rarity.label.prefix(1)))\($0.relic.vaulted ? " [V]" : "")" }
                            Text("Relics: " + tags.joined(separator: ", "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(12)
        }
    }
}

private struct FissurePicksTab: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var inventory = InventoryStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Record rewards picked from fissures", isOn: $engine.countPickedRewards)
                Spacer()
                TextField("Your Warframe IGN", text: $engine.playerIGN)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }
            if inventory.recentPicks.isEmpty {
                Text("No fissure picks recorded yet. Turn on 'Record rewards picked from fissures' above to log drops when the fissure reward timer closes.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(inventory.recentPicks) { p in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(p.itemName).bold()
                                Text("\(p.timestamp.formatted(date: .abbreviated, time: .shortened)) · \(p.sourceNote)")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(fmtPlat(p.platAtPick)).monospacedDigit()
                            if p.addedToInventory {
                                Badge("IN INVENTORY", .green)
                            } else {
                                Button("+1 Inventory") {
                                    inventory.commitPickToInventory(id: p.id)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
}

// MARK: - Phase 3: warframe.market Account & One-Click Listings

struct MarketAccountView: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var market = MarketStore.shared
    @ObservedObject private var panelState = PanelState.shared

    @State private var tokenInput = ""
    @State private var errorMsg: String?
    @State private var itemToList = ""
    @State private var orderType = "sell"
    @State private var listPlat = "10"
    @State private var listQty = 1
    @State private var suggestionNote = ""
    @State private var editingOrder: MyMarketOrder?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Account Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("warframe.market Account").font(.title3.bold())
                    Text(market.authStatus).font(.caption).foregroundStyle(market.isSignedIn ? .green : .secondary)
                }
                Spacer()
                if market.isSignedIn {
                    Button("Refresh my listings") {
                        Task { try? await market.refreshMyOrders() }
                    }
                    .disabled(market.isBusy)
                    Button("Sign out") {
                        Task { await market.signOut() }
                    }
                }
            }

            if let errorMsg {
                Text(errorMsg).font(.caption).foregroundStyle(.orange)
            }

            if !market.isSignedIn {
                SignInBox(tokenInput: $tokenInput, errorMsg: $errorMsg)
            } else {
                // One-Click Create Listing Bar
                GroupBox("Post a listing (price suggested from live top orders)") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            TextField("Item name (e.g. Ash Prime Systems Blueprint)", text: $itemToList)
                                .textFieldStyle(.roundedBorder)
                            Button("Suggest price") {
                                Task { await loadSuggestedPrice() }
                            }
                            .disabled(itemToList.trimmingCharacters(in: .whitespaces).isEmpty)
                            Picker("", selection: $orderType) {
                                Text("Sell").tag("sell")
                                Text("Buy").tag("buy")
                            }
                            .labelsHidden()
                            .frame(width: 80)
                            TextField("Plat", text: $listPlat)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 68)
                            Stepper("Qty \(listQty)", value: $listQty, in: 1...99)
                                .frame(width: 110)
                            Button("Post Listing") {
                                Task { await postListing() }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(market.isBusy || itemToList.isEmpty || Int(listPlat) == nil)
                        }
                        if !suggestionNote.isEmpty {
                            Text(suggestionNote).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(4)
                }

                // Active Listings
                Text("Your listings (\(market.myOrders.count))").font(.headline)
                if market.myOrders.isEmpty {
                    Text("No active orders returned by warframe.market.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(market.myOrders) { o in
                            MyOrderRow(order: o, errorMsg: $errorMsg)
                        }
                    }
                }
            }
        }
        .padding(12)
        .onAppear { consumePrefilledItem() }
        .onChange(of: panelState.prefilledListingItem) { _, _ in consumePrefilledItem() }
    }

    private func consumePrefilledItem() {
        if let item = panelState.prefilledListingItem {
            itemToList = item
            panelState.prefilledListingItem = nil
            Task { await loadSuggestedPrice() }
        }
    }

    private func loadSuggestedPrice() async {
        let trimmed = itemToList.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let s = await market.suggestListingPrice(for: trimmed)
        listPlat = String(s.suggested)
        let low = s.lowestSell.map { "\($0)p" } ?? "none"
        let high = s.highestBuy.map { "\($0)p" } ?? "none"
        suggestionNote = "Live market: lowest online seller \(low) · highest online buyer \(high)"
    }

    private func postListing() async {
        errorMsg = nil
        guard let plat = Int(listPlat), plat > 0 else { return }
        do {
            try await market.createOrder(itemName: itemToList.trimmingCharacters(in: .whitespaces),
                                         type: orderType,
                                         platinum: plat,
                                         quantity: listQty)
            suggestionNote = "Posted \(orderType) order for \(itemToList) at \(plat)p."
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}

private struct SignInBox: View {
    @ObservedObject private var market = MarketStore.shared
    @Binding var tokenInput: String
    @Binding var errorMsg: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                GroupBox("Option 1: Sign in with warframe.market (OAuth2 PKCE)") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Uses warframe.market's OAuth page in your browser — no password ever enters RelicLens. Needs an approved OAuth Client ID from warframe.market (T-011).")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            TextField("OAuth Client ID (once issued by warframe.market)", text: $market.oauthClientID)
                                .textFieldStyle(.roundedBorder)
                            Button("Sign in with Browser") {
                                if let url = market.beginOAuthAuthorizeURL() {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(market.oauthClientID.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(6)
                }

                GroupBox("Option 2: Paste your own session JWT token (Stored in macOS Keychain only)") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Fallback while waiting on an OAuth client ID. RelicLens stores your token exclusively in the macOS Keychain and never asks for or stores your password.")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            SecureField("Paste warframe.market JWT token…", text: $tokenInput)
                                .textFieldStyle(.roundedBorder)
                            Button("Connect") {
                                Task {
                                    errorMsg = nil
                                    do {
                                        try await market.signInWithToken(tokenInput)
                                        tokenInput = ""
                                    } catch {
                                        errorMsg = error.localizedDescription
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(market.isBusy || tokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(6)
                }
            }
        }
    }
}

private struct MyOrderRow: View {
    let order: MyMarketOrder
    @ObservedObject private var market = MarketStore.shared
    @Binding var errorMsg: String?
    @State private var platText: String = ""
    @State private var qty: Int = 1

    var body: some View {
        HStack(spacing: 10) {
            Badge(order.type.uppercased(), order.type == "sell" ? .green : .cyan)
            Text(order.itemName).font(.callout.bold())
            if !order.visible { Badge("HIDDEN", .gray) }
            Spacer()
            TextField("Plat", text: $platText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 58)
            Stepper("×\(qty)", value: $qty, in: 1...999)
                .frame(width: 88)
            Button("Save") {
                if let p = Int(platText), p > 0 {
                    Task {
                        do { try await market.updateOrder(id: order.id, platinum: p, quantity: qty, visible: order.visible) }
                        catch { errorMsg = error.localizedDescription }
                    }
                }
            }
            .controlSize(.small)
            Button(order.visible ? "Hide" : "Show") {
                Task {
                    do { try await market.updateOrder(id: order.id, platinum: order.platinum, quantity: order.quantity, visible: !order.visible) }
                    catch { errorMsg = error.localizedDescription }
                }
            }
            .controlSize(.small)
            Button("Sold 1") {
                Task {
                    do { try await market.confirmSaleOnOrder(id: order.id, soldQuantity: 1) }
                    catch { errorMsg = error.localizedDescription }
                }
            }
            .controlSize(.small)
            Button(role: .destructive) {
                Task {
                    do { try await market.deleteOrder(id: order.id) }
                    catch { errorMsg = error.localizedDescription }
                }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
        }
        .onAppear {
            platText = String(order.platinum)
            qty = order.quantity
        }
    }
}

// MARK: - Phase 4: Trades, Confirmations, Currency History & Free Analytics

struct TradesAndStatsView: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var trades = TradeStore.shared
    @ObservedObject private var market = MarketStore.shared
    @State private var showAddSheet = false
    @State private var errorMsg: String?

    var body: some View {
        let stats = trades.analytics()
        VStack(alignment: .leading, spacing: 10) {
            // Pending Listing Confirmations (Rule 4 / D-006)
            if !trades.pendingConfirmations.isEmpty {
                GroupBox("Confirm warframe.market listing updates after sale") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(trades.pendingConfirmations) { c in
                            HStack {
                                Text("Sold **\(c.itemName)** for \(c.salePlat)p — update your \(c.listedPlat)p listing (qty \(c.currentQuantity))?")
                                    .font(.callout)
                                Spacer()
                                Button("Confirm (-1 / Close)") {
                                    Task {
                                        do { try await trades.approveConfirmation(id: c.id, using: market) }
                                        catch { errorMsg = error.localizedDescription }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                Button("Dismiss") {
                                    trades.dismissConfirmation(id: c.id)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(4)
                }
            }

            if let errorMsg {
                Text(errorMsg).font(.caption).foregroundStyle(.orange)
            }

            // Analytics Summary Cards
            HStack(spacing: 12) {
                StatCard(title: "Net Plat (All-time)", value: "\(stats.netPlatAllTime >= 0 ? "+" : "")\(stats.netPlatAllTime)p", color: stats.netPlatAllTime >= 0 ? .green : .red)
                StatCard(title: "7-Day Net", value: "\(stats.netPlat7d >= 0 ? "+" : "")\(stats.netPlat7d)p", color: .yellow)
                StatCard(title: "30-Day Net", value: "\(stats.netPlat30d >= 0 ? "+" : "")\(stats.netPlat30d)p", color: .cyan)
                StatCard(title: "Trades", value: "\(stats.totalTrades) (\(stats.salesCount)S / \(stats.purchasesCount)B)", color: .white)
                StatCard(title: "Avg Sale", value: String(format: "%.1fp", stats.averageSalePlat), color: .orange)
            }

            // Currency History Sparkline
            if trades.currencyHistory.count >= 2 {
                GroupBox("Platinum counter history (\(trades.currencyHistory.last?.platinum ?? 0)p latest)") {
                    PlatSparkline(snapshots: trades.currencyHistory)
                        .frame(height: 54)
                        .padding(.vertical, 2)
                }
            }

            HStack {
                Text("Trade History").font(.headline)
                Spacer()
                Button("Log Trade Manually…") { showAddSheet = true }
                    .buttonStyle(.borderedProminent)
                Button("Copy CSV") { copyToClipboard(trades.exportCSV()) }
                if engine.keepTradeProofs {
                    Button("Open Proof Folder") { NSWorkspace.shared.open(trades.proofsDir) }
                }
            }

            if trades.trades.isEmpty {
                Text("No trades recorded yet. Press ⌃⌥R on a trade confirmation screen, turn on trade detection in Overlay settings, or log a trade above.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    List {
                        ForEach(trades.trades) { tr in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(tr.partner).bold()
                                        Text(tr.timestamp.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    let soldText = tr.itemsGiven.isEmpty ? "" : "Gave: \(tr.itemsGiven.joined(separator: ", "))"
                                    let gotText = tr.itemsReceived.isEmpty ? "" : "Got: \(tr.itemsReceived.joined(separator: ", "))"
                                    Text([soldText, gotText].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(tr.netPlat >= 0 ? "+" : "")\(tr.netPlat)p")
                                    .font(.callout.bold())
                                    .monospacedDigit()
                                    .foregroundStyle(tr.netPlat >= 0 ? .green : .orange)
                                Button(role: .destructive) {
                                    trades.removeTrade(id: tr.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(minWidth: 420)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Top Sold Items").font(.subheadline.bold())
                        if stats.topSoldItems.isEmpty {
                            Text("No item sales yet.").font(.caption).foregroundStyle(.secondary)
                        } else {
                            ForEach(stats.topSoldItems.prefix(6)) { it in
                                HStack {
                                    Text(it.itemName).font(.caption).lineLimit(1)
                                    Spacer()
                                    Text("\(it.tradesCount)× · +\(it.totalPlat)p")
                                        .font(.caption.bold()).monospacedDigit().foregroundStyle(.green)
                                }
                            }
                        }
                        Divider()
                        Text("Frequent Partners").font(.subheadline.bold())
                        ForEach(stats.topPartners.prefix(5)) { p in
                            HStack {
                                Text(p.partner).font(.caption).lineLimit(1)
                                Spacer()
                                Text("\(p.tradesCount) trades")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(8)
                    .frame(minWidth: 230, maxWidth: 280)
                }
            }
        }
        .padding(12)
        .sheet(isPresented: $showAddSheet) {
            ManualTradeSheet()
        }
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().foregroundStyle(color)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
    }
}

private struct PlatSparkline: View {
    let snapshots: [CurrencySnapshot]

    var body: some View {
        GeometryReader { geo in
            let vals = snapshots.map { Double($0.platinum) }
            let minV = vals.min() ?? 0
            let maxV = max(minV + 1, vals.max() ?? 1)
            Path { path in
                for (i, v) in vals.enumerated() {
                    let x = geo.size.width * CGFloat(i) / CGFloat(max(1, vals.count - 1))
                    let y = geo.size.height * (1.0 - CGFloat((v - minV) / (maxV - minV)))
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(Color.yellow, lineWidth: 2)
        }
    }
}

private struct ManualTradeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var partner = ""
    @State private var itemGiven = ""
    @State private var platReceived = ""
    @State private var itemReceived = ""
    @State private var platGiven = ""
    @State private var adjustInv = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Log a Trade").font(.headline)
            TextField("Partner name (optional)", text: $partner).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Item you gave/sold (optional)", text: $itemGiven).textFieldStyle(.roundedBorder)
                TextField("Plat you gave", text: $platGiven).textFieldStyle(.roundedBorder).frame(width: 110)
            }
            HStack {
                TextField("Item you received/bought (optional)", text: $itemReceived).textFieldStyle(.roundedBorder)
                TextField("Plat you received", text: $platReceived).textFieldStyle(.roundedBorder).frame(width: 125)
            }
            Toggle("Update local Inventory counts for traded items", isOn: $adjustInv)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save Trade") {
                    let given = itemGiven.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    let recv = itemReceived.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    TradeStore.shared.recordTrade(partner: partner,
                                                  itemsGiven: given,
                                                  platGiven: Int(platGiven) ?? 0,
                                                  itemsReceived: recv,
                                                  platReceived: Int(platReceived) ?? 0,
                                                  note: "Manual entry",
                                                  activeOrders: MarketStore.shared.myOrders,
                                                  adjustInventory: adjustInv ? InventoryStore.shared : nil)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 480)
    }
}

// MARK: - Phase 5: Rivens (OCR Grader, Reroll Compare, Live Auctions & Sniper)

struct RivensView: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var rivens = RivenStore.shared
    @State private var subTab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("", selection: $subTab) {
                    Text("Grader & Live Auctions").tag(0)
                    Text("Riven Sniper (\(rivens.watches.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 320)
                Spacer()
                Text(rivens.statusText).font(.caption).foregroundStyle(.secondary)
                Button("Scan Riven / Reroll on Screen") {
                    engine.scanRivenScreen()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 12)

            Divider()

            if subTab == 0 {
                RivenExplorerPane()
            } else {
                RivenSniperPane()
            }
        }
        .padding(.top, 4)
    }
}

private struct RivenExplorerPane: View {
    @ObservedObject private var rivens = RivenStore.shared
    @State private var weaponSearch = ""
    @State private var selectedWeaponSlug = "torid"
    @State private var pos1 = "critical_chance"
    @State private var pos2 = "critical_damage"
    @State private var pos3 = ""
    @State private var neg = "zoom"
    @State private var manualReport: RivenGradeReport?
    @State private var valuation: RivenValuation?
    @State private var isLoading = false
    @State private var copiedAuctionID: String?

    var body: some View {
        HSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    // Show latest OCR scan / reroll comparison if present
                    if let g1 = rivens.lastPrimaryGrade {
                        GroupBox("Last Scanned Riven: \(g1.weaponName)") {
                            VStack(alignment: .leading, spacing: 6) {
                                if let g2 = rivens.lastCandidateGrade {
                                    Text(RivenGrader.compareReroll(current: g1, candidate: g2))
                                        .font(.callout.bold()).foregroundStyle(.green)
                                    Text("Current: \(g1.overallGrade) (\(Int(g1.overallScore)) pts)  →  New: \(g2.overallGrade) (\(Int(g2.overallScore)) pts)")
                                        .font(.caption)
                                } else {
                                    Text("Grade \(g1.overallGrade) (\(Int(g1.overallScore))/100) — \(g1.summary)")
                                        .font(.callout.bold()).foregroundStyle(.yellow)
                                }
                                ForEach((rivens.lastCandidateGrade ?? g1).gradedStats) { st in
                                    Text("[\(st.tierLetter)] \(st.rawText) — \(st.desirabilityNote)")
                                        .font(.caption)
                                }
                            }
                            .padding(4)
                        }
                    }

                    // Manual Grader & Auction Finder
                    GroupBox("Manual Riven Grader & Price Check") {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Filter weapon (e.g. Torid, Glaive, Latron)…", text: $weaponSearch)
                                .textFieldStyle(.roundedBorder)
                            let filteredWeapons = rivens.weapons.filter {
                                weaponSearch.isEmpty || $0.name.localizedCaseInsensitiveContains(weaponSearch)
                            }
                            Picker("Weapon", selection: $selectedWeaponSlug) {
                                ForEach(filteredWeapons.prefix(80), id: \.slug) { w in
                                    Text(String(format: "%@ (%.2f)", w.name, w.disposition)).tag(w.slug)
                                }
                            }
                            Picker("Positive 1", selection: $pos1) {
                                ForEach(rivens.attributes, id: \.slug) { Text($0.name).tag($0.slug) }
                            }
                            Picker("Positive 2", selection: $pos2) {
                                ForEach(rivens.attributes, id: \.slug) { Text($0.name).tag($0.slug) }
                            }
                            Picker("Positive 3", selection: $pos3) {
                                Text("None (2 positives)").tag("")
                                ForEach(rivens.attributes, id: \.slug) { Text($0.name).tag($0.slug) }
                            }
                            Picker("Negative (Curse)", selection: $neg) {
                                Text("None").tag("")
                                ForEach(rivens.attributes, id: \.slug) { Text($0.name).tag($0.slug) }
                            }
                            Button("Grade & Find Similar Auctions") {
                                Task { await runManualCheck() }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isLoading || rivens.weapons.isEmpty)
                        }
                        .padding(6)
                    }

                    if let r = manualReport {
                        GroupBox("Grade \(r.overallGrade) (\(Int(r.overallScore))/100) — \(r.summary)") {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(r.gradedStats) { s in
                                    Text("[\(s.tierLetter)] \(s.attributeName): \(s.desirabilityNote)")
                                        .font(.caption)
                                }
                            }
                            .padding(4)
                        }
                    }
                }
                .padding(10)
            }
            .frame(minWidth: 370)

            // Live Similar Auctions Pane
            VStack(alignment: .leading, spacing: 8) {
                let activeVal = valuation ?? rivens.lastValuation
                Text("Similar warframe.market Riven Auctions").font(.headline)
                if isLoading {
                    ProgressView("Searching riven auctions…")
                } else if let v = activeVal {
                    HStack(spacing: 16) {
                        Text("Weapon floor: \(v.floorBuyout.map { "\($0)p" } ?? "–")")
                            .font(.callout)
                        Text("Similar rolls median: \(v.similarMedianPlat.map { "\($0)p" } ?? "–")")
                            .font(.callout.bold()).foregroundStyle(.yellow)
                    }
                    List(v.closestAuctions) { a in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text("\(a.buyoutPrice ?? a.startingPrice)p")
                                    .font(.callout.bold()).foregroundStyle(.yellow)
                                Text(a.rivenName.isEmpty ? a.weaponSlug : a.rivenName).bold()
                                Text("MR\(a.masteryLevel) · ↻\(a.rerolls) · R\(a.modRank)")
                                    .font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                Text(a.sellerStatus)
                                    .font(.caption2)
                                    .foregroundStyle(a.sellerStatus == "ingame" ? .green : .secondary)
                                Button(copiedAuctionID == a.id ? "Copied!" : "Copy /w") {
                                    let wName = rivens.weapons.first(where: { $0.slug == a.weaponSlug })?.name ?? a.weaponSlug
                                    copyToClipboard(a.whisperText(weaponName: wName))
                                    copiedAuctionID = a.id
                                }
                                .controlSize(.small)
                            }
                            let statLine = a.attributes.map {
                                String(format: "%@%.1f %@", $0.positive ? "+" : "", $0.value, $0.slug.replacingOccurrences(of: "_", with: " "))
                            }.joined(separator: " · ")
                            Text(statLine).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text("Scan a Riven on screen or click 'Grade & Find Similar Auctions' to load live buyout prices.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(10)
            .frame(minWidth: 400)
        }
    }

    private func runManualCheck() async {
        guard let w = rivens.weapons.first(where: { $0.slug == selectedWeaponSlug }) else { return }
        let posSlugs = [pos1, pos2, pos3].filter { !$0.isEmpty }
        var stats: [ParsedRivenStat] = posSlugs.map { slug in
            let name = rivens.attributes.first(where: { $0.slug == slug })?.name ?? slug
            return ParsedRivenStat(value: 100, rawText: "+\(name)", attributeSlug: slug, isNegative: false)
        }
        if !neg.isEmpty {
            let name = rivens.attributes.first(where: { $0.slug == neg })?.name ?? neg
            stats.append(ParsedRivenStat(value: -40, rawText: "-\(name)", attributeSlug: neg, isNegative: true))
        }
        let card = ParsedRivenCard(weaponName: w.name, weaponSlug: w.slug, rivenName: nil, stats: stats, masteryRank: nil, rerolls: nil)
        manualReport = RivenGrader.grade(card: card, weapon: w, attributes: rivens.attributes)

        isLoading = true
        valuation = try? await rivens.searchAuctions(weaponSlug: w.slug, positiveSlugs: Set(posSlugs), hasNegative: !neg.isEmpty)
        isLoading = false
    }
}

private struct RivenSniperPane: View {
    @ObservedObject private var rivens = RivenStore.shared
    @State private var weaponSlug = "torid"
    @State private var pos1 = "critical_chance"
    @State private var pos2 = "critical_damage"
    @State private var requireNeg = false
    @State private var maxPlat = "400"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Polls warframe.market riven buyouts every 3 minutes and posts a macOS notification when an online seller lists a matching roll under your max price.")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                Picker("Weapon", selection: $weaponSlug) {
                    ForEach(rivens.weapons, id: \.slug) { Text($0.name).tag($0.slug) }
                }
                .frame(width: 200)
                Picker("Stat 1", selection: $pos1) {
                    ForEach(rivens.attributes, id: \.slug) { Text($0.name).tag($0.slug) }
                }
                .frame(width: 190)
                Picker("Stat 2", selection: $pos2) {
                    Text("Any").tag("")
                    ForEach(rivens.attributes, id: \.slug) { Text($0.name).tag($0.slug) }
                }
                .frame(width: 180)
                Toggle("Has curse", isOn: $requireNeg)
                TextField("Max plat", text: $maxPlat).textFieldStyle(.roundedBorder).frame(width: 75)
                Button("Add Watch") {
                    if let mp = Int(maxPlat), mp > 0 {
                        let wName = rivens.weapons.first(where: { $0.slug == weaponSlug })?.name ?? weaponSlug
                        let pos = [pos1, pos2].filter { !$0.isEmpty }
                        rivens.addWatch(weaponSlug: weaponSlug, weaponName: wName, positives: pos, requireNegative: requireNeg, maxPlat: mp)
                    }
                }
                .buttonStyle(.borderedProminent)
            }

            if rivens.watches.isEmpty {
                Text("No Riven Sniper watches active.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(rivens.watches) { w in
                        HStack {
                            Toggle("", isOn: Binding(get: { w.enabled }, set: { _ in rivens.toggleWatch(id: w.id) }))
                                .labelsHidden()
                            VStack(alignment: .leading) {
                                Text("\(w.weaponName) · ≤ \(w.maxBuyoutPlat)p · \(w.requiredPositives.joined(separator: " + "))\(w.requireNegative ? " + curse" : "")")
                                    .bold()
                                if let last = w.lastMatchSummary {
                                    Text("Last match: \(last)").font(.caption2).foregroundStyle(.green)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) { rivens.removeWatch(id: w.id) } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(12)
    }
}

// MARK: - Phase 6: Foundry Crafting Trees & Mastery Helper

struct FoundryMasteryView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared

    @State private var query = ""
    @State private var filter = 0 // 0: Unmastered, 1: Ready to Craft, 2: Mastered, 3: All
    @State private var category = "All"
    @State private var selectedName: String?

    private let categories = ["All", "Warframes", "Primary", "Secondary", "Melee", "Archwing", "Sentinels", "Pets"]

    private var filteredItems: [MasteryEquipment] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return foundry.catalogue.filter { eq in
            if category != "All" && eq.category != category { return false }
            if !q.isEmpty && !eq.name.lowercased().contains(q) { return false }
            let isM = foundry.isMastered(eq.name)
            switch filter {
            case 0: return !isM
            case 1: return !isM && foundry.isReadyToCraft(eq, inventory: inventory)
            case 2: return isM
            default: return true
            }
        }
    }

    var body: some View {
        let prog = foundry.progress()
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(prog.rankLabel) · \(prog.masteredCount)/\(prog.totalCount) Mastered (\(prog.earnedXP.formatted()) XP)")
                        .font(.headline)
                    ProgressView(value: Double(prog.xpIntoCurrentRank), total: Double(max(1, prog.xpNeededForNextRank)))
                        .frame(width: 320)
                }
                Spacer()
                Button("Scan Profile → Equipment Page") {
                    engine.scanProfileMasteryPage(markAllVisible: false)
                }
                .buttonStyle(.borderedProminent)
                Button("Refresh Catalogue") {
                    Task { await foundry.refreshCatalogueIfNeeded(force: true) }
                }
            }
            .padding(.horizontal, 12)

            HStack {
                TextField("Search Warframes, weapons, companions…", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("Category", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                .frame(width: 170)
                Picker("", selection: $filter) {
                    Text("Unmastered").tag(0)
                    Text("Ready to Craft").tag(1)
                    Text("Mastered").tag(2)
                    Text("All").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 330)
            }
            .padding(.horizontal, 12)

            Divider()

            let items = filteredItems
            HSplitView {
                List(items, selection: $selectedName) { eq in
                    let isM = foundry.isMastered(eq.name)
                    let ready = foundry.isReadyToCraft(eq, inventory: inventory)
                    HStack {
                        Button {
                            foundry.toggleMastered(eq.name)
                        } label: {
                            Image(systemName: isM ? "checkmark.seal.fill" : "circle")
                                .foregroundStyle(isM ? .yellow : .secondary)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(eq.name).bold()
                                if eq.isPrime { Badge("PRIME", .yellow) }
                                if !isM && ready { Badge("READY", .green) }
                            }
                            Text("\(eq.category) · MR \(eq.masteryReq) · \(eq.masteryXP.formatted()) XP")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .frame(minWidth: 360)

                Group {
                    if let sel = selectedName, let eq = foundry.catalogue.first(where: { $0.name == sel }) {
                        CraftingTreePane(equipment: eq)
                    } else {
                        Text("Pick any Warframe or weapon to see its crafting tree, owned parts, and relic sources")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 380)
            }
        }
        .padding(.top, 4)
        .onAppear {
            if foundry.catalogue.isEmpty {
                foundry.seedFromPrimeSets(store.sets)
            }
        }
    }
}

private struct CraftingTreePane: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared
    let equipment: MasteryEquipment

    var body: some View {
        let isM = foundry.isMastered(equipment.name)
        let comps = foundry.componentStatus(for: equipment, inventory: inventory)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading) {
                        Text(equipment.name).font(.title3.bold())
                        Text("\(equipment.category) · Mastery Req \(equipment.masteryReq) · Max Rank \(equipment.maxRank) (\(equipment.masteryXP.formatted()) XP)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(isM ? "Marked Mastered ✓" : "Mark Mastered") {
                        foundry.toggleMastered(equipment.name)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if let credits = equipment.buildPrice {
                    Text("Foundry build cost: \(credits.formatted()) Credits")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Divider()
                Text("Crafting Tree & Components").font(.subheadline.bold())

                if comps.isEmpty {
                    Text("No sub-components listed (market/dojo blueprint or direct acquisition).")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(comps, id: \.component.name) { entry in
                        let c = entry.component
                        let have = entry.owned
                        let isTracked = c.name.contains("Prime") || c.name.contains("Blueprint")
                        let relics = store.relicsDropping(c.name)
                        let plat = store.priceMap[c.name]?.plat ?? store.items[c.name]?.plat
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Image(systemName: (!isTracked || have >= c.count) ? "checkmark.circle.fill" : "circle.dashed")
                                    .foregroundStyle(have >= c.count ? .green : (isTracked ? .orange : .secondary))
                                Text("\(c.name) ×\(c.count)").font(.callout.bold())
                                Spacer()
                                if isTracked {
                                    Text("Owned: \(have)")
                                        .font(.caption).monospacedDigit()
                                        .foregroundStyle(have >= c.count ? .green : .orange)
                                }
                                if let plat {
                                    Text(fmtPlat(plat)).font(.caption).monospacedDigit().foregroundStyle(.yellow)
                                }
                            }
                            if have < c.count, !relics.isEmpty {
                                let openRelics = relics.filter { !$0.relic.vaulted }
                                let list = (openRelics.isEmpty ? relics : openRelics).prefix(5)
                                let desc = list.map { "\($0.relic.id) (\($0.rarity.label))\( $0.relic.vaulted ? " [Vaulted]" : "")" }.joined(separator: ", ")
                                Text("Drops from: \(desc)")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
            .padding(12)
        }
    }
}
