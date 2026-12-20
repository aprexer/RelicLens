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
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var market = MarketStore.shared
    @State private var filter = InventoryFilter()
    @State private var addItemQuery = ""
    @State private var statusBanner: String?
    @State private var confirmClearInventory = false

    private var activeListingNames: Set<String> {
        Set(market.myOrders.filter(\.visible).map(\.itemName))
    }

    private var ownedRows: [InventoryDisplayRow] {
        let _ = foundry.mastered.count
        return inventory.filteredRows(filter: filter,
                                      using: store,
                                      isMastered: { foundry.isMastered($0) },
                                      activeListingNames: activeListingNames)
    }

    var body: some View {
        let rows = ownedRows
        let filteredTotals = InventoryStore.filteredTotals(rows)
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
                    Button("Clear", role: .destructive) { confirmClearInventory = true }
                        .confirmationDialog("Clear your whole scanned inventory?",
                                            isPresented: $confirmClearInventory) {
                            Button("Clear Inventory", role: .destructive) { inventory.clearAll() }
                        } message: {
                            Text("This removes every scanned item and count. Copy CSV first if you want a backup.")
                        }
                }
            }

            Text("Open Equipment → Inventory → Prime Parts in Warframe and click 'Scan Inventory Page' once per page as you scroll. RelicLens never clicks or scrolls the game for you.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let statusBanner {
                Text(statusBanner).font(.caption).foregroundStyle(.green)
            }

            HStack {
                TextField("Filter owned items…", text: $filter.query)
                    .textFieldStyle(.roundedBorder)
                Picker("Min plat", selection: $filter.minPlat) {
                    Text("Any plat").tag(0.0)
                    Text("≥ 5p").tag(5.0)
                    Text("≥ 10p").tag(10.0)
                    Text("≥ 15p").tag(15.0)
                }
                .frame(width: 145)
                Menu("Add item manually…") {
                    ForEach(store.searchPrices(addItemQuery).prefix(30)) { row in
                        Button(row.name) { inventory.adjustCount(by: 1, for: row.name) }
                    }
                }
                .frame(width: 170)
            }

            // T-027 AlecaFrame-style Inventory Filters
            HStack(spacing: 12) {
                Toggle(">1 owned", isOn: $filter.moreThanOne)
                Toggle("Vaulted", isOn: $filter.vaultedOnly)
                Toggle("Set complete", isOn: $filter.setCompleteOnly)
                Toggle("Listed", isOn: $filter.listingPlacedOnly)
                Toggle("Mastered", isOn: $filter.masteredOnly)
                Spacer()
                if filter != InventoryFilter() {
                    Button("Reset filters") { filter = InventoryFilter() }
                        .controlSize(.mini)
                }
            }
            .toggleStyle(.checkbox)
            .font(.caption)

            if rows.isEmpty {
                Text(inventory.counts.isEmpty
                     ? "No inventory items recorded yet. Scan a Prime Parts page in Warframe or add items above."
                     : "No owned items match the current filters.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(rows) { r in
                        InventoryItemRow(row: r)
                    }
                }
            }

            // T-027 Filtered Totals Footer
            HStack {
                Text("Showing \(filteredTotals.items) item\(filteredTotals.items == 1 ? "" : "s") (\(filteredTotals.units) total units)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Filtered total: ~\(fmtPlat(filteredTotals.plat)) · \(filteredTotals.ducats) ducats")
                    .font(.caption.bold())
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
}

private struct InventoryItemRow: View {
    let row: InventoryDisplayRow
    @ObservedObject private var inventory = InventoryStore.shared
    @ObservedObject private var market = MarketStore.shared

    var body: some View {
        let quote = market.liveQuotes[row.name]
        HStack(spacing: 8) {
            Text(row.name).font(.callout.bold())
            if row.vaulted { Badge("VAULTED", .orange) }
            if row.setComplete { Badge("SET READY", .green) }
            if row.hasActiveListing { Badge("LISTED", .cyan) }
            if row.isMastered { Badge("MASTERED", .yellow) }
            Spacer()
            // Live WTS (lowest sell) / WTB (highest buy) from cached top orders (fetched lazily for visible rows only)
            HStack(spacing: 6) {
                Text(quote?.wts.map { "WTS \($0)p" } ?? "WTS –")
                    .font(.caption2.bold())
                    .monospacedDigit()
                    .foregroundStyle(quote?.wts != nil ? .green : .secondary)
                    .frame(width: 56, alignment: .trailing)
                Text(quote?.wtb.map { "WTB \($0)p" } ?? "WTB –")
                    .font(.caption2.bold())
                    .monospacedDigit()
                    .foregroundStyle(quote?.wtb != nil ? .cyan : .secondary)
                    .frame(width: 56, alignment: .trailing)
            }
            Text("\(fmtPlat(row.avgPlat)) avg")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 68, alignment: .trailing)
            Text(row.ducats > 0 ? "\(row.ducats)d" : "")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
            HStack(spacing: 4) {
                Button("–") { inventory.adjustCount(by: -1, for: row.name) }
                    .controlSize(.small)
                Text("×\(row.count)")
                    .font(.callout.bold())
                    .monospacedDigit()
                    .frame(width: 34, alignment: .center)
                Button("+") { inventory.adjustCount(by: 1, for: row.name) }
                    .controlSize(.small)
            }
            Button("List…") {
                ControlPanel.shared.openMarketListing(for: row.name)
            }
            .controlSize(.small)
        }
        .task(id: row.name) {
            // Only fetch live WTS/WTB for tradeable items (skip plain relics unless priced) while this row is visible.
            guard !row.name.hasSuffix(" Relic") else { return }
            await market.fetchQuoteIfNeeded(for: row.name)
        }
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
    @ObservedObject private var inventory = InventoryStore.shared
    @ObservedObject private var panelState = PanelState.shared

    @State private var tokenInput = ""
    @State private var errorMsg: String?
    @State private var statusNote: String?
    @State private var itemToList = ""
    @State private var orderType = "sell"
    @State private var listPlat = "10"
    @State private var listQty = 1
    @State private var suggestionNote = ""
    @State private var confirmHideAll = false
    @State private var confirmShowAll = false
    @State private var confirmDeleteHidden = false
    @State private var confirmDeleteAll = false
    @State private var checkingPrices = false

    var body: some View {
        let audit = MarketStore.auditOrders(market.myOrders,
                                            inventoryHasData: !inventory.counts.isEmpty,
                                            ownedCount: { inventory.ownedCount(for: $0) })
        let hiddenIDs = market.myOrders.filter { !$0.visible }.map(\.id)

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
            if let statusNote {
                Text(statusNote).font(.caption).foregroundStyle(.green)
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

                // Active Listings + Bulk Actions (T-026 — every write asks for explicit confirmation)
                HStack(spacing: 8) {
                    Text("Your listings (\(market.myOrders.count))").font(.headline)
                    if !audit.overListedOrderIDs.isEmpty {
                        Badge("! \(audit.overListedOrderIDs.count) OVER-LISTED", .red)
                    }
                    Spacer()
                    Button(checkingPrices ? "Checking…" : "Check Live Lowest") {
                        Task { await checkLiveLowestForOrders() }
                    }
                    .controlSize(.small)
                    .disabled(checkingPrices || market.myOrders.isEmpty)
                    Button("Hide All") { confirmHideAll = true }
                        .controlSize(.small)
                        .disabled(market.isBusy || market.myOrders.allSatisfy { !$0.visible })
                    Button("Show All") { confirmShowAll = true }
                        .controlSize(.small)
                        .disabled(market.isBusy || market.myOrders.allSatisfy(\.visible))
                    if !hiddenIDs.isEmpty {
                        Button("Delete Hidden (\(hiddenIDs.count))", role: .destructive) { confirmDeleteHidden = true }
                            .controlSize(.small)
                            .disabled(market.isBusy)
                    }
                    Button("Delete All", role: .destructive) { confirmDeleteAll = true }
                        .controlSize(.small)
                        .disabled(market.isBusy || market.myOrders.isEmpty)
                }

                if market.myOrders.isEmpty {
                    Text("No active orders returned by warframe.market.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(market.myOrders) { o in
                            let owned = inventory.ownedCount(for: o.itemName)
                            let overListed = audit.overListedOrderIDs.contains(o.id)
                            MyOrderRow(order: o,
                                       ownedCount: owned,
                                       isOverListed: overListed,
                                       errorMsg: $errorMsg,
                                       statusNote: $statusNote)
                        }
                    }
                }

                // T-026 Total Listed Value Footer
                HStack(spacing: 12) {
                    Text("Total listed value (sell): **\(audit.totalSellListedPlat.formatted())p** (\(audit.visibleSellCount) visible)")
                        .font(.caption)
                        .foregroundStyle(.yellow)
                    if audit.visibleBuyCount > 0 {
                        Text("· Buy orders: \(audit.totalBuyListedPlat.formatted())p (\(audit.visibleBuyCount))")
                            .font(.caption).foregroundStyle(.cyan)
                    }
                    if audit.hiddenCount > 0 {
                        Text("· \(audit.hiddenCount) hidden")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if inventory.counts.isEmpty {
                        Text("Scan Inventory to flag over-listed orders (!)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(12)
        .onAppear { consumePrefilledItem() }
        .onChange(of: panelState.prefilledListingItem) { _, _ in consumePrefilledItem() }
        .alert("Hide all visible listings?", isPresented: $confirmHideAll) {
            Button("Hide All") { Task { await runBulkVisibility(visible: false) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This sets visible = false on every currently visible warframe.market listing.")
        }
        .alert("Show all hidden listings?", isPresented: $confirmShowAll) {
            Button("Show All") { Task { await runBulkVisibility(visible: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This sets visible = true on all \(audit.hiddenCount) hidden warframe.market listing(s).")
        }
        .alert("Delete all hidden listings?", isPresented: $confirmDeleteHidden) {
            Button("Delete Hidden", role: .destructive) {
                Task { await runBulkDelete(ids: hiddenIDs, adjective: "hidden ") }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Permanently deletes \(hiddenIDs.count) hidden warframe.market listing(s). This cannot be undone.")
        }
        .alert("Delete ALL warframe.market listings?", isPresented: $confirmDeleteAll) {
            Button("Delete All", role: .destructive) {
                Task { await runBulkDelete(ids: market.myOrders.map(\.id), adjective: "") }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Permanently deletes all \(market.myOrders.count) active and hidden warframe.market listings. This cannot be undone.")
        }
    }

    private func runBulkVisibility(visible: Bool) async {
        errorMsg = nil
        do {
            let n = try await market.setAllOrdersVisibility(visible: visible)
            let plural = n == 1 ? "" : "s"
            statusNote = visible
                ? "Made \(n) listing\(plural) visible on warframe.market."
                : "Hid \(n) listing\(plural) on warframe.market."
        } catch {
            errorMsg = error.localizedDescription
        }
    }

    private func runBulkDelete(ids: [String], adjective: String) async {
        errorMsg = nil
        do {
            let n = try await market.deleteOrders(ids: ids)
            let plural = n == 1 ? "" : "s"
            statusNote = "Deleted \(n) \(adjective)listing\(plural)."
        } catch {
            errorMsg = error.localizedDescription
        }
    }

    private func checkLiveLowestForOrders() async {
        checkingPrices = true
        defer { checkingPrices = false }
        let names = Array(Set(market.myOrders.map(\.itemName))).sorted()
        for name in names {
            if Task.isCancelled { return }
            await market.fetchQuoteIfNeeded(for: name, force: true)
        }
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
    let ownedCount: Int
    let isOverListed: Bool
    @ObservedObject private var market = MarketStore.shared
    @Binding var errorMsg: String?
    @Binding var statusNote: String?
    @State private var platText: String = ""
    @State private var qty: Int = 1
    @State private var confirmSyncOwned = false

    var body: some View {
        let quote = market.liveQuotes[order.itemName]
        HStack(spacing: 8) {
            Badge(order.type.uppercased(), order.type == "sell" ? .green : .cyan)
            if isOverListed {
                Text("!")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.red))
                    .help("Over-listed: listing ×\(order.quantity), but scanned inventory has ×\(ownedCount)")
            }
            Text(order.itemName).font(.callout.bold()).lineLimit(1)
            if !order.visible { Badge("HIDDEN", .gray) }
            if let low = quote?.wts {
                let undercut = order.type == "sell" && order.platinum > low
                Text("Low \(low)p")
                    .font(.caption2.bold())
                    .monospacedDigit()
                    .foregroundStyle(undercut ? .orange : .green)
                    .help(undercut ? "Lowest online seller is \(low)p (your listing is \(order.platinum)p)" : "Competitive with lowest online seller (\(low)p)")
            }
            Spacer()
            if isOverListed {
                Button(ownedCount > 0 ? "Set ×\(ownedCount)" : "Hide (0 owned)") {
                    confirmSyncOwned = true
                }
                .controlSize(.mini)
                .tint(.orange)
            }
            TextField("Plat", text: $platText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 56)
            Stepper("×\(qty)", value: $qty, in: 1...999)
                .frame(width: 84)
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
        .onChange(of: order.platinum) { _, newPlat in platText = String(newPlat) }
        .onChange(of: order.quantity) { _, newQty in qty = newQty }
        .task(id: order.id) {
            await market.fetchQuoteIfNeeded(for: order.itemName)
        }
        .alert(ownedCount > 0 ? "Set listing quantity to \(ownedCount)?" : "Hide listing with 0 owned?",
               isPresented: $confirmSyncOwned) {
            Button(ownedCount > 0 ? "Set to ×\(ownedCount)" : "Hide Listing") {
                Task {
                    errorMsg = nil
                    do {
                        try await market.syncOrderQuantityToOwned(id: order.id, ownedCount: ownedCount)
                        statusNote = ownedCount > 0
                            ? "Updated \(order.itemName) listing quantity to ×\(ownedCount)."
                            : "Hid \(order.itemName) listing (0 owned in inventory)."
                    } catch { errorMsg = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Scanned inventory shows ×\(ownedCount) of \(order.itemName), while this listing is for ×\(order.quantity).")
        }
    }
}

// MARK: - Phase 4: Trades, Confirmations, Currency History & Free Analytics

private func tradeSide(_ items: [String], _ plat: Int) -> String {
    var parts = items
    if plat > 0 { parts.append("\(plat)p") }
    return parts.isEmpty ? "nothing" : parts.joined(separator: ", ")
}

struct TradesAndStatsView: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var trades = TradeStore.shared
    @ObservedObject private var market = MarketStore.shared
    @State private var showAddSheet = false
    @State private var errorMsg: String?
    @State private var exportNote: String?

    var body: some View {
        let stats = trades.analytics()
        VStack(alignment: .leading, spacing: 10) {
            // Trades seen on the confirmation screen, not yet known to have completed.
            if !trades.unconfirmedTrades.isEmpty {
                GroupBox("Did these trades go through?") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(trades.unconfirmedTrades) { c in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("With **\(c.partner)**: gave \(tradeSide(c.itemsGiven, c.platGiven)), got \(tradeSide(c.itemsReceived, c.platReceived))")
                                        .font(.callout)
                                    Text(c.netPlat != 0
                                         ? "Seen \(c.detectedAt.formatted(date: .omitted, time: .shortened)). Confirms by itself if your platinum changes by \(c.netPlat > 0 ? "+" : "")\(c.netPlat)p."
                                         : "Seen \(c.detectedAt.formatted(date: .omitted, time: .shortened)). No plat involved, so please confirm it yourself.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("It went through") { trades.confirmDetectedTrade(id: c.id) }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                Button("Cancelled") { trades.discardDetectedTrade(id: c.id) }
                                    .controlSize(.small)
                            }
                        }
                    }
                    .padding(4)
                }
            }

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
            if let exportNote {
                Text(exportNote).font(.caption).foregroundStyle(.green)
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
                Menu("Export…") {
                    Button("Save Trades & Currency as JSON…") {
                        saveExportFile(defaultName: "reliclens-trades.json",
                                       contentType: .json,
                                       data: trades.exportCombinedJSON())
                    }
                    Button("Save Trades as CSV…") {
                        saveExportFile(defaultName: "reliclens-trades.csv",
                                       contentType: .commaSeparatedText,
                                       data: Data(trades.exportCSV().utf8))
                    }
                    Button("Save Currency History as CSV…") {
                        saveExportFile(defaultName: "reliclens-currency.csv",
                                       contentType: .commaSeparatedText,
                                       data: Data(trades.exportCurrencyCSV().utf8))
                    }
                    Divider()
                    Button("Copy Trades CSV to Clipboard") {
                        copyToClipboard(trades.exportCSV())
                        exportNote = "Copied trades CSV to clipboard."
                    }
                }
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

    private func saveExportFile(defaultName: String, contentType: UTType, data: Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = [contentType]
        panel.canCreateDirectories = true
        panel.level = aboveFullscreenLevel
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                errorMsg = nil
                exportNote = "Saved export to \(url.lastPathComponent)"
            } catch {
                errorMsg = "Couldn't save export: \(error.localizedDescription)"
            }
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

// MARK: - AlecaFrame-Style Mastery, Missing Primes & Whole-Profile Progress Hub

struct FoundryMasteryView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared

    @State private var mainMode = 0 // 0: Missing Primes, 1: Easiest Mastery Up, 2: Whole Profile
    @State private var showSyncGuide = false
    @State private var showMROverridePopover = false
    @State private var mrInput = ""
    @State private var nextRankXPInput = ""
    @State private var totalXPInput = ""

    var body: some View {
        let prog = foundry.progress(using: store)
        let primeRows = foundry.primeChecklist(store: store, inventory: inventory)
        let readyPrimes = primeRows.filter { !$0.isMastered && $0.isReadyToCraft }.count
        let oneAwayPrimes = primeRows.filter { !$0.isMastered && !$0.isReadyToCraft && ($0.requiredUnits - $0.ownedUnits) == 1 }.count

        VStack(alignment: .leading, spacing: 8) {
            // Hero Mastery & Prime Summary Bar
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(prog.rankLabel)
                            .font(.title2.bold())
                            .foregroundStyle(.yellow)
                        Text("→ \(prog.nextRankLabel) in \(prog.xpRemainingToNextRank.formatted()) XP")
                            .font(.callout.bold())
                        Button(prog.bonusXP == 0 && prog.masteredCount > 0 ? "Sync Real MR (+Intrinsics)…" : "Sync MR…") {
                            mrInput = prog.rank > 0 ? String(prog.rank) : ""
                            nextRankXPInput = ""
                            totalXPInput = prog.earnedXP > 0 ? String(prog.earnedXP) : ""
                            showMROverridePopover.toggle()
                        }
                        .controlSize(.mini)
                        .tint(prog.bonusXP == 0 && prog.masteredCount > 0 ? .orange : .accentColor)
                        .popover(isPresented: $showMROverridePopover) {
                            MROverrideSheet(mrInput: $mrInput, nextRankXPInput: $nextRankXPInput, totalXPInput: $totalXPInput)
                                .frame(width: 390)
                        }
                    }
                    HStack(spacing: 10) {
                        ProgressView(value: Double(prog.xpIntoCurrentRank), total: Double(max(1, prog.xpNeededForNextRank)))
                            .frame(width: 210)
                        let framesNeeded = Int(ceil(Double(prog.xpRemainingToNextRank) / 6_000.0))
                        let weapsNeeded = Int(ceil(Double(prog.xpRemainingToNextRank) / 3_000.0))
                        if prog.bonusXP > 0 {
                            Text("~\(framesNeeded) Frames / \(weapsNeeded) Weaps · +\(prog.bonusXP.formatted()) Star Chart/Intrinsics")
                                .font(.caption2).foregroundStyle(.secondary)
                        } else if prog.masteredCount > 0 {
                            Text("Equipment XP only (Star Chart & Intrinsics not added yet)")
                                .font(.caption2).foregroundStyle(.orange)
                        } else {
                            Text("(~\(framesNeeded) Warframes or \(weapsNeeded) Weapons)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }

                Divider().frame(height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Primes: \(prog.primesMastered)/\(prog.primesTotal) Mastered")
                        .font(.callout.bold())
                    Text("\(readyPrimes) Ready to Craft · \(oneAwayPrimes) 1 Part Away · Profile \(prog.masteredCount)/\(prog.totalCount)")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Spacer()

                if engine.liveSyncMode != .off {
                    Button {
                        engine.liveSyncMode = .off
                    } label: {
                        Label("Stop Live Sync", systemImage: "stop.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }

                Button {
                    showSyncGuide.toggle()
                } label: {
                    Label(showSyncGuide ? "Hide Sync Guide" : "Sync My Profile & Primes", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 12)

            if showSyncGuide || (prog.masteredCount == 0 && inventory.counts.isEmpty) {
                GuidedSyncDrawer(onDismiss: { showSyncGuide = false })
                    .padding(.horizontal, 12)
            }

            // 3 Main AlecaFrame Sub-Views
            HStack {
                Picker("", selection: $mainMode) {
                    Text("Missing Primes (\(max(0, prog.primesTotal - prog.primesMastered)))").tag(0)
                    Text("Easiest Mastery Rank-Up").tag(1)
                    Text("Whole Profile (\(prog.masteredCount)/\(prog.totalCount))").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 560)
                Spacer()
                Text(foundry.statusText).font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)

            Divider()

            switch mainMode {
            case 0:
                MissingPrimesTab(rows: primeRows)
            case 1:
                EasiestMasteryTab()
            default:
                WholeProfileChecklistTab()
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

private struct MROverrideSheet: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var foundry = FoundryStore.shared
    @Binding var mrInput: String
    @Binding var nextRankXPInput: String
    @Binding var totalXPInput: String
    @State private var note = ""

    var body: some View {
        let prog = foundry.progress(using: store)
        VStack(alignment: .leading, spacing: 10) {
            Text("Sync Your Real In-Game Mastery Rank").font(.headline)
            Text("Warframe's Equipment screen only lists gear XP. Star Chart nodes, Steel Path, Railjack Intrinsics (up to 75k XP) and Duviri Intrinsics (up to 60k XP) add extra XP on top.\n\nEnter your in-game MR and \"Next Rank in\" XP once — RelicLens stores that Star Chart/Intrinsics bonus so every future weapon or Warframe keeps advancing your MR bar automatically.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text("Current MR:").frame(width: 110, alignment: .leading)
                TextField("e.g. 25", text: $mrInput).textFieldStyle(.roundedBorder).frame(width: 72)
                Text("(31 = LR 1)").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text("Next Rank in XP:").frame(width: 110, alignment: .leading)
                TextField("optional, e.g. 42500", text: $nextRankXPInput).textFieldStyle(.roundedBorder).frame(width: 145)
                Button("Sync MR") {
                    if let mr = Int(mrInput.trimmingCharacters(in: .whitespaces)), (0...60).contains(mr) {
                        let rem = Int(nextRankXPInput.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
                        foundry.setInGameMastery(rank: mr, xpToNextRank: rem)
                        note = "Synced! Star Chart/Intrinsics offset saved (+\(foundry.bonusMasteryXP.formatted()) XP)."
                    }
                }
                .buttonStyle(.borderedProminent)
            }

            Divider()
            HStack(spacing: 8) {
                Text("Or Total XP:").frame(width: 110, alignment: .leading)
                TextField("e.g. 1620000", text: $totalXPInput).textFieldStyle(.roundedBorder).frame(width: 145)
                Button("Apply XP") {
                    let clean = totalXPInput.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
                    if let xp = Int(clean), xp >= 0 {
                        foundry.setInGameTotalXP(xp)
                        note = "Synced! Star Chart/Intrinsics offset saved (+\(foundry.bonusMasteryXP.formatted()) XP)."
                    }
                }
            }

            Text("Equipment XP: \(prog.equipmentXP.formatted())  ·  Star Chart/Intrinsics bonus: +\(prog.bonusXP.formatted())  ·  Total: \(prog.earnedXP.formatted()) XP")
                .font(.caption2).foregroundStyle(.secondary)

            if !note.isEmpty {
                Text(note).font(.caption).foregroundStyle(.green)
            }
            if foundry.bonusMasteryXP > 0 || foundry.overrideTotalXP != nil {
                Button("Reset to Equipment-Only XP", role: .destructive) {
                    foundry.bonusMasteryXP = 0
                    foundry.overrideTotalXP = nil
                    note = "Cleared Star Chart/Intrinsics offset."
                }
                .controlSize(.small)
            }
        }
        .padding(12)
    }
}

private struct GuidedSyncDrawer: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var store: DataStore
    @ObservedObject private var foundry = FoundryStore.shared
    let onDismiss: () -> Void
    @State private var importNote: String?

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("How to sync your whole Warframe profile safely (no memory reading — 100% screen-based)", systemImage: "shield.lefthalf.filled")
                        .font(.subheadline.bold())
                    Spacer()
                    Button("Close") { onDismiss() }.controlSize(.small)
                }

                if !engine.liveSyncStatus.isEmpty {
                    Text(engine.liveSyncStatus)
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }

                HStack(alignment: .top, spacing: 10) {
                    // Step 1: Profile Mastery
                    VStack(alignment: .leading, spacing: 5) {
                        Text("1. Sync Mastered Items (Whole Profile)").font(.caption.bold())
                        Text("In Warframe: **Esc → Show Profile → Equipment** (any sort order). Click below and scroll top to bottom — RelicLens only marks items with **MAX RANK** underneath and skips every grey tile automatically.")
                            .font(.caption2).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Button(engine.liveSyncMode == .profileAuto ? "● Stop Profile Sync" : "Live Sync Profile (Skips Grey)") {
                                engine.liveSyncMode = (engine.liveSyncMode == .profileAuto) ? .off : .profileAuto
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                            .tint(engine.liveSyncMode == .profileAuto ? .green : .accentColor)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Divider().frame(height: 68)

                    // Step 2: Owned Prime Parts & Relics
                    VStack(alignment: .leading, spacing: 5) {
                        Text("2. Sync Owned Prime Parts & Relics").font(.caption.bold())
                        Text("In Warframe: **Esc → Equipment → Inventory → Prime Parts** (and **Void Relics**). Turn this on and scroll down — every part & `×N` stack count merges automatically!")
                            .font(.caption2).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Button(engine.liveSyncMode == .inventoryParts ? "● Stop Inventory Sync" : "Live Sync Inventory & Relics") {
                                engine.liveSyncMode = (engine.liveSyncMode == .inventoryParts) ? .off : .inventoryParts
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                            .tint(engine.liveSyncMode == .inventoryParts ? .green : .accentColor)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Divider().frame(height: 68)

                    // Step 3: Quick Shortcuts & Import
                    VStack(alignment: .leading, spacing: 5) {
                        Text("3. Quick Shortcuts & Import").font(.caption.bold())
                        HStack(spacing: 6) {
                            Button("Mark MK1s Mastered") {
                                let mk1s = foundry.catalogue.map(\.name).filter { $0.hasPrefix("MK1-") }
                                foundry.markBulk(mk1s, mastered: true)
                                importNote = "Marked \(mk1s.count) MK1 weapons Mastered."
                            }
                            .controlSize(.small)
                            Button("Paste WFInfo / List") {
                                if let clip = NSPasteboard.general.string(forType: .string) {
                                    let n = foundry.importMasteredList(clip)
                                    importNote = n > 0 ? "Imported \(n) mastered items from clipboard." : "No matching item names found in clipboard."
                                }
                            }
                            .controlSize(.small)
                        }
                        if let importNote {
                            Text(importNote).font(.caption2).foregroundStyle(.green)
                        } else {
                            Text("Or click the ○ next to any item below to check it off.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 245, alignment: .leading)
                }
            }
            .padding(4)
        }
    }
}

// MARK: - Sub-Tab 1: Missing Primes (AlecaFrame Prime Progress)

/// Remembers the "From Relics" odds between refreshes. This tab also redraws whenever a live
/// warframe.market price arrives, and those prices don't change the odds, so only recompute when
/// the relic data, inventory, mastered list or refinement changes.
@MainActor
private final class RelicOddsCache {
    private struct Key: Equatable {
        let dataVersion: Int
        let mastered: Set<String>
        let refinement: Refinement
        let inventory: [String: Int]
    }
    private var key: Key?
    private var value: [String: PrimeRelicOdds] = [:]

    func odds(store: DataStore, mastered: Set<String>, refinement: Refinement,
              inventory: InventoryStore) -> [String: PrimeRelicOdds] {
        let k = Key(dataVersion: store.relicDataVersion, mastered: mastered,
                    refinement: refinement, inventory: inventory.counts)
        if k == key { return value }
        let list = RelicPlanner.primeCompletionOdds(sets: store.sets,
                                                    mastered: mastered,
                                                    refinement: refinement,
                                                    relicsDropping: { store.relicsDropping($0) },
                                                    ownedItem: { inventory.ownedCount(for: $0) },
                                                    ownedRelic: { inventory.ownedCount(for: "\($0) Relic") })
        value = Dictionary(list.map { ($0.primeSet.id, $0) }, uniquingKeysWith: { a, _ in a })
        key = k
        return value
    }
}

private struct MissingPrimesTab: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared
    @ObservedObject private var market = MarketStore.shared
    let rows: [PrimeProgressRow]

    @State private var query = ""
    @State private var statusFilter = 0 // 0: Missing, 1: Ready, 2: 1-2 Missing, 3: Farmable/Owned Relics, 4: Cheap (<25p), 5: Favourites, 6: Mastered, 7: All
    @State private var category = "All"
    @State private var sortMode = 0     // 0: Closest, 1: With Platinum (Cheapest), 2: From Relics (Best Odds), 3: Most Owned Relics, 4: Name
    @State private var selectedID: String?
    @State private var oddsCache = RelicOddsCache()

    private let categories = ["All", "Warframes", "Primary", "Secondary", "Melee", "Sentinels", "Archwing"]

    private func liveCostToFinish(_ r: PrimeProgressRow) -> Double {
        var sum = 0.0
        for p in r.parts where p.missingCount > 0 {
            if let wts = market.liveQuotes[p.part.name]?.wts {
                sum += Double(wts * p.missingCount)
            } else {
                sum += p.missingPlatCost
            }
        }
        if r.ownedUnits == 0, let setWTS = market.liveQuotes[r.primeSet.setMarketName]?.wts, setWTS > 0, sum > 0 {
            return min(Double(setWTS), sum)
        }
        return sum > 0 ? sum : r.platToFinish
    }

    private func filteredRows(oddsByID: [String: PrimeRelicOdds]) -> [PrimeProgressRow] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var list = rows.filter { r in
            if category != "All" && r.primeSet.type != category { return false }
            if !q.isEmpty && !r.primeSet.id.lowercased().contains(q)
                && !r.parts.contains(where: { $0.part.name.lowercased().contains(q) }) {
                return false
            }
            switch statusFilter {
            case 0: return !r.isMastered
            case 1: return !r.isMastered && r.isReadyToCraft
            case 2: return !r.isMastered && !r.isReadyToCraft && (r.requiredUnits - r.ownedUnits) <= 2 && r.ownedUnits > 0
            case 3: return !r.isMastered && (!r.primeSet.vaulted || r.hasUnvaultedRelicsForMissing || r.ownedRelicsForMissingCount > 0)
            case 4: return !r.isMastered && r.platToFinish > 0 && r.platToFinish <= 25
            case 5: return foundry.isFavorite(r.primeSet.id)
            case 6: return r.isMastered
            default: return true
            }
        }

        switch sortMode {
        case 0:
            list.sort {
                let f0 = Double($0.ownedUnits) / Double(max(1, $0.requiredUnits))
                let f1 = Double($1.ownedUnits) / Double(max(1, $1.requiredUnits))
                if abs(f0 - f1) > 0.001 { return f0 > f1 }
                if $0.ownedRelicsForMissingCount != $1.ownedRelicsForMissingCount {
                    return $0.ownedRelicsForMissingCount > $1.ownedRelicsForMissingCount
                }
                return $0.platToFinish < $1.platToFinish
            }
        case 1: // T-029: With Platinum (cheapest missing parts first, using live sell quotes when cached)
            list.sort {
                if $0.isReadyToCraft != $1.isReadyToCraft { return $0.isReadyToCraft }
                let c0 = liveCostToFinish($0)
                let c1 = liveCostToFinish($1)
                let p0 = c0 > 0 ? c0 : 9999
                let p1 = c1 > 0 ? c1 : 9999
                if abs(p0 - p1) > 0.01 { return p0 < p1 }
                return $0.primeSet.id < $1.primeSet.id
            }
        case 2: // T-029: From Relics (exact solo completion probability from owned relics, highest first)
            list.sort {
                let o0 = oddsByID[$0.primeSet.id]?.completionProbability ?? ($0.isReadyToCraft ? 1.0 : 0.0)
                let o1 = oddsByID[$1.primeSet.id]?.completionProbability ?? ($1.isReadyToCraft ? 1.0 : 0.0)
                if abs(o0 - o1) > 1e-6 { return o0 > o1 }
                if $0.ownedRelicsForMissingCount != $1.ownedRelicsForMissingCount {
                    return $0.ownedRelicsForMissingCount > $1.ownedRelicsForMissingCount
                }
                return $0.primeSet.id < $1.primeSet.id
            }
        case 3:
            list.sort {
                if $0.ownedRelicsForMissingCount != $1.ownedRelicsForMissingCount {
                    return $0.ownedRelicsForMissingCount > $1.ownedRelicsForMissingCount
                }
                return !$0.primeSet.vaulted && $1.primeSet.vaulted
            }
        default:
            list.sort { $0.primeSet.id < $1.primeSet.id }
        }
        return list
    }

    var body: some View {
        let oddsByID = oddsCache.odds(store: store, mastered: foundry.mastered,
                                      refinement: engine.plannerRefinement, inventory: inventory)
        let items = filteredRows(oddsByID: oddsByID)

        VStack(alignment: .leading, spacing: 6) {
            if inventory.counts.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(.cyan)
                    Text("Want RelicLens to check off Prime parts you already own automatically? Open **Inventory → Prime Parts** in Warframe and click:")
                        .font(.caption)
                    Spacer()
                    Button(engine.liveSyncMode == .inventoryParts ? "● Stop Inventory Sync" : "Live Sync Inventory") {
                        engine.liveSyncMode = (engine.liveSyncMode == .inventoryParts) ? .off : .inventoryParts
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(engine.liveSyncMode == .inventoryParts ? .green : .cyan)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.cyan.opacity(0.12)))
                .padding(.horizontal, 12)
            }
            HStack(spacing: 8) {
                TextField("Search Prime or part (e.g. Wisp Prime, Nikana, Systems)…", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("Type", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                .frame(width: 135)
                Picker("Show", selection: $statusFilter) {
                    Text("Missing (Unmastered)").tag(0)
                    Text("Ready to Craft").tag(1)
                    Text("1–2 Parts Away").tag(2)
                    Text("Farmable / Owned Relics").tag(3)
                    Text("Cheap (< 25p to finish)").tag(4)
                    Text("★ Favourites").tag(5)
                    Text("Mastered").tag(6)
                    Text("All Primes").tag(7)
                }
                .frame(width: 195)
                Picker("Sort", selection: $sortMode) {
                    Text("Closest to Done").tag(0)
                    Text("With Platinum (Cheapest)").tag(1)
                    Text("From Relics (Best Odds)").tag(2)
                    Text("Most Owned Relics").tag(3)
                    Text("Name").tag(4)
                }
                .frame(width: 200)
                if sortMode == 2 {
                    Picker("", selection: $engine.plannerRefinement) {
                        ForEach(Refinement.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 105)
                    .help("Refinement used to calculate solo completion odds from your owned relics")
                }
            }
            .padding(.horizontal, 12)

            HSplitView {
                List(items, selection: $selectedID) { row in
                    PrimeChecklistListRow(row: row,
                                          relicOdds: oddsByID[row.primeSet.id],
                                          livePlatOverride: liveCostToFinish(row))
                }
                .frame(minWidth: 460)

                Group {
                    if let sel = selectedID, let r = rows.first(where: { $0.id == sel }) {
                        MissingPrimeDetailPane(row: r, relicOdds: oddsByID[r.primeSet.id])
                    } else if let first = items.first {
                        MissingPrimeDetailPane(row: first, relicOdds: oddsByID[first.primeSet.id])
                    } else {
                        Text("No matching Prime items.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 380)
            }
        }
    }
}

private struct PrimeChecklistListRow: View {
    @ObservedObject private var foundry = FoundryStore.shared
    let row: PrimeProgressRow
    var relicOdds: PrimeRelicOdds? = nil
    var livePlatOverride: Double? = nil

    var body: some View {
        let isFav = foundry.isFavorite(row.primeSet.id)
        let finishCost = livePlatOverride ?? row.platToFinish
        HStack(alignment: .center, spacing: 8) {
            Button {
                foundry.toggleMastered(row.primeSet.id)
            } label: {
                Image(systemName: row.isMastered ? "checkmark.seal.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(row.isMastered ? .yellow : .secondary)
            }
            .buttonStyle(.plain)

            Button {
                foundry.toggleFavorite(row.primeSet.id)
            } label: {
                Image(systemName: isFav ? "star.fill" : "star")
                    .font(.caption)
                    .foregroundStyle(isFav ? .yellow : .secondary.opacity(0.6))
            }
            .buttonStyle(.plain)
            .help(isFav ? "Remove from favourites" : "Add to favourites")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(row.primeSet.id).font(.callout.bold())
                    Text("+\(row.masteryXP.formatted()) XP")
                        .font(.caption2.bold())
                        .foregroundStyle(row.masteryXP >= 6_000 ? .cyan : .secondary)
                    if row.primeSet.vaulted {
                        Badge("VAULTED", .orange)
                    } else {
                        Badge("IN DROPS", .green)
                    }
                    if let odds = relicOdds, !row.isMastered, !row.isReadyToCraft, odds.completionProbability > 0.005 {
                        Badge("\(pct(odds.completionProbability)) FROM RELICS", .mint)
                    } else if row.ownedRelicsForMissingCount > 0 && !row.isReadyToCraft {
                        Badge("\(row.ownedRelicsForMissingCount) RELICS OWNED", .green)
                    }
                }

                // Inline Part Checklist Pills (just like AlecaFrame!)
                HStack(spacing: 4) {
                    ForEach(row.parts) { p in
                        let ok = p.missingCount == 0
                        Text("\(ok ? "✓" : "✗") \(p.shortLabel)")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 4)
                                .fill(ok ? Color.green.opacity(0.24) : Color.orange.opacity(0.18)))
                            .foregroundStyle(ok ? .green : .orange)
                    }
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                if row.isMastered {
                    Badge("MASTERED", .yellow)
                } else if row.isReadyToCraft {
                    Badge("READY TO CRAFT", .green)
                } else {
                    Text("\(row.ownedUnits)/\(row.requiredUnits) parts")
                        .font(.caption.bold()).monospacedDigit()
                    if finishCost > 0 {
                        Text("~\(Int(finishCost.rounded()))p to finish")
                            .font(.caption2.bold())
                            .monospacedDigit()
                            .foregroundStyle(.yellow)
                    }
                }
            }
        }
        .padding(.vertical, 3)
    }
}

private struct MissingPrimeDetailPane: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared
    let row: PrimeProgressRow
    var relicOdds: PrimeRelicOdds? = nil

    @State private var partOrders: [String: [MarketOrder]] = [:]
    @State private var partSlugs: [String: String] = [:]
    @State private var setOrders: [MarketOrder] = []
    @State private var setSlug: String = ""
    @State private var loadingLive = false
    @State private var refreshNonce = 0
    @State private var copiedOrderID: String?
    @State private var copiedBanner: String?

    /// Live total plat to buy just the missing pieces using the cheapest online seller per part
    /// (falls back to market avg while a part's live orders are still loading).
    private var liveMissingPartsTotal: (plat: Double, allLive: Bool) {
        var sum = 0.0
        var allLive = true
        for p in row.parts where p.missingCount > 0 {
            if let low = partOrders[p.part.name]?.first?.platinum {
                sum += Double(low * p.missingCount)
            } else {
                allLive = false
                sum += p.missingPlatCost
            }
        }
        return (sum, allLive)
    }

    var body: some View {
        let missingCount = row.parts.filter { $0.missingCount > 0 }.count
        let liveMissing = liveMissingPartsTotal
        let liveSetLow = setOrders.first?.platinum
        let liveSetURL = URL(string: "https://warframe.market/items/\(setSlug.isEmpty ? PriceRow.marketSlug(for: row.primeSet.setMarketName) : setSlug)")!

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(row.primeSet.id).font(.title2.bold())
                            if row.primeSet.vaulted { Badge("VAULTED", .orange) }
                            else { Badge("IN DROPS", .green) }
                        }
                        Text("\(row.primeSet.type) · Mastery Req \(row.masteryReq) · +\(row.masteryXP.formatted()) Mastery XP")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        refreshNonce += 1
                    } label: {
                        Label(loadingLive ? "Loading…" : "Refresh Sellers", systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .disabled(loadingLive)

                    Button {
                        NSWorkspace.shared.open(liveSetURL)
                    } label: {
                        Label("warframe.market", systemImage: "arrow.up.right.square")
                    }
                    .controlSize(.small)

                    Button(row.isMastered ? "Mastered ✓" : "Mark Mastered") {
                        foundry.toggleMastered(row.primeSet.id)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }

                // Live Cost Summary Box (Missing Parts vs Full Set — just like AlecaFrame)
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Parts owned").font(.caption2).foregroundStyle(.secondary)
                        Text("\(row.ownedUnits) / \(row.requiredUnits)").font(.headline)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(liveMissing.allLive && missingCount > 0 ? "Buy missing parts (live)" : "Est. missing parts")
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(row.isReadyToCraft ? "0 plat (Ready!)" : fmtPlat(liveMissing.plat))
                            .font(.headline).foregroundStyle(row.isReadyToCraft ? .green : .yellow)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(liveSetLow != nil ? "Buy full set (live)" : "Full Set avg")
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(liveSetLow.map { "\($0) plat" } ?? fmtPlat(row.fullSetPlat))
                            .font(.headline)
                    }
                    if let odds = relicOdds, !row.isReadyToCraft, odds.totalRelevantOwnedRelics > 0 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("From owned relics (\(engine.plannerRefinement.label))")
                                .font(.caption2).foregroundStyle(.secondary)
                            Text("\(pct(odds.completionProbability)) (\(odds.totalRelevantOwnedRelics) relics)")
                                .font(.headline)
                                .foregroundStyle(odds.completionProbability >= 0.5 ? .mint : .orange)
                        }
                    }
                    Spacer()
                    if !row.isReadyToCraft, let setP = liveSetLow, liveMissing.plat > 0 {
                        let diff = Int((liveMissing.plat - Double(setP)).rounded())
                        if diff >= 2 {
                            Badge("FULL SET SAVES \(diff)p", .green)
                        } else if diff <= -2 {
                            Badge("BUYING PARTS SAVES \(-diff)p", .cyan)
                        }
                    }
                    if loadingLive {
                        ProgressView().controlSize(.small)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                if let banner = copiedBanner {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(banner).font(.caption.bold()).foregroundStyle(.green)
                        Spacer()
                        Text("Switch to Warframe chat & press ⌘V").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.green.opacity(0.15)))
                }

                // Live Complete Set Sellers (shown when missing 2+ parts so you can compare & whisper in 1 click)
                if missingCount >= 2 && !setOrders.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("Live Complete Set Sellers (\(row.primeSet.setMarketName))")
                                .font(.caption.bold())
                            Spacer()
                            Button("Open Set ↗") { NSWorkspace.shared.open(liveSetURL) }
                                .controlSize(.mini)
                        }
                        ForEach(setOrders.prefix(3)) { o in
                            LiveSellerRow(order: o,
                                          itemName: row.primeSet.setMarketName,
                                          isCopied: copiedOrderID == o.id) {
                                copyWhisper(order: o, itemName: row.primeSet.setMarketName)
                            }
                        }
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.yellow.opacity(0.25), lineWidth: 1))
                }

                Divider()
                HStack {
                    Text("Missing & Owned Parts — Live warframe.market Sellers").font(.subheadline.bold())
                    Spacer()
                    Text("Click Copy /w → paste in Warframe chat").font(.caption2).foregroundStyle(.secondary)
                }

                ForEach(row.parts) { p in
                    let done = p.missingCount == 0
                    let sellers = partOrders[p.part.name] ?? []
                    let pSlug = partSlugs[p.part.name] ?? PriceRow.marketSlug(for: p.part.name)
                    let partURL = URL(string: "https://warframe.market/items/\(pSlug)")!

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: done ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(done ? .green : .orange)
                            Text(p.part.name).font(.callout.bold())
                            if !done, let low = sellers.first?.platinum {
                                Badge("LIVE \(low)p", .yellow)
                            }
                            Spacer()
                            if !done {
                                Button("+1 Bought") {
                                    inventory.adjustCount(by: 1, for: p.part.name)
                                }
                                .controlSize(.mini)
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
                            }
                            Button("–") { inventory.adjustCount(by: -1, for: p.part.name) }.controlSize(.mini)
                            Text("\(p.ownedCount)/\(p.part.requiredCount)")
                                .font(.callout.bold()).monospacedDigit()
                                .foregroundStyle(done ? .green : .orange)
                            Button("+") { inventory.adjustCount(by: 1, for: p.part.name) }.controlSize(.mini)
                            Button("↗") { NSWorkspace.shared.open(partURL) }
                                .help("Open \(p.part.name) on warframe.market")
                                .controlSize(.mini)
                        }

                        if !done {
                            // 1. Owned Relics + Exact Solo Drop Odds (T-029)
                            if !p.ownedRelics.isEmpty {
                                let partProb = relicOdds?.partOdds.first(where: { $0.partName == p.part.name })?.probability
                                let probSuffix = partProb.map { " · \(pct($0)) chance (\(engine.plannerRefinement.label), solo)" } ?? ""
                                let ownedDesc = p.ownedRelics.map { "\($0.relicID) (×\($0.ownedCount), \($0.rarity.label))" }.joined(separator: ", ")
                                Text("🟢 Crack relics you ALREADY OWN: \(ownedDesc)\(probSuffix)")
                                    .font(.caption).foregroundStyle(.green)
                            }

                            // 2. Unvaulted Relics + Top Mission to Farm
                            if !p.unvaultedRelics.isEmpty {
                                Text("🪐 Unvaulted relics: \(p.unvaultedRelics.prefix(6).joined(separator: ", "))")
                                    .font(.caption)
                                if let firstRelic = p.unvaultedRelics.first,
                                   let topFarm = store.farmLocations(for: firstRelic).first {
                                    Text(String(format: "   Best farm for %@: %@ (%.1f%%)", firstRelic, topFarm.place, topFarm.chance))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            } else if p.ownedRelics.isEmpty {
                                Text("🔒 Vaulted part — buy from a live seller below or check Varzia's Prime Resurgence.")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }

                            // 3. Inline Live warframe.market Sellers (auto-loaded, 1-click Copy /w!)
                            if sellers.isEmpty {
                                HStack(spacing: 6) {
                                    if loadingLive {
                                        ProgressView().controlSize(.mini)
                                        Text("Fetching live warframe.market sellers (avg \(fmtPlat(p.unitPlat)))…")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    } else {
                                        Text("No online sellers right now (avg \(fmtPlat(p.unitPlat))).")
                                            .font(.caption2).foregroundStyle(.secondary)
                                        Button("Retry") {
                                            Task { await loadSinglePart(p.part.name, force: true) }
                                        }
                                        .controlSize(.mini)
                                    }
                                }
                            } else {
                                VStack(spacing: 4) {
                                    ForEach(sellers.prefix(5)) { o in
                                        LiveSellerRow(order: o,
                                                      itemName: p.part.name,
                                                      isCopied: copiedOrderID == o.id) {
                                            copyWhisper(order: o, itemName: p.part.name)
                                        }
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(done ? 0.03 : 0.06)))
                }
            }
            .padding(12)
        }
        .task(id: "\(row.id)-\(refreshNonce)") {
            await loadAllLiveSellers(force: refreshNonce > 0)
        }
    }

    private func copyWhisper(order: MarketOrder, itemName: String) {
        copyToClipboard(order.whisperText(itemName: itemName))
        copiedOrderID = order.id
        copiedBanner = "Copied /w \(order.sellerName) for \(itemName) (\(order.platinum)p)"
    }

    private func loadSinglePart(_ partName: String, force: Bool) async {
        if let res = try? await MarketStore.shared.topOrders(for: partName, forceRefresh: force) {
            partOrders[partName] = res.sell
            partSlugs[partName] = res.slug
        }
    }

    private func loadAllLiveSellers(force: Bool) async {
        loadingLive = true
        copiedOrderID = nil
        copiedBanner = nil
        if !force {
            partOrders = [:]
            partSlugs = [:]
            setOrders = []
            setSlug = ""
        }
        defer { loadingLive = false }

        // Load missing parts first (what the player needs most), then the full set for comparison.
        let missingParts = row.parts.filter { $0.missingCount > 0 }
        for p in missingParts {
            if Task.isCancelled { return }
            if let res = try? await MarketStore.shared.topOrders(for: p.part.name, forceRefresh: force) {
                if Task.isCancelled { return }
                partOrders[p.part.name] = res.sell
                partSlugs[p.part.name] = res.slug
            }
        }
        if Task.isCancelled { return }
        if !row.isReadyToCraft,
           let setRes = try? await MarketStore.shared.topOrders(for: row.primeSet.setMarketName, forceRefresh: force) {
            if Task.isCancelled { return }
            setOrders = setRes.sell
            setSlug = setRes.slug
        }
    }
}

private struct LiveSellerRow: View {
    let order: MarketOrder
    let itemName: String
    let isCopied: Bool
    let onCopy: () -> Void

    var body: some View {
        let inGame = order.sellerStatus.lowercased() == "ingame"
        HStack(spacing: 8) {
            Circle()
                .fill(inGame ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text("\(order.platinum)p")
                .font(.caption.bold())
                .monospacedDigit()
                .foregroundStyle(.yellow)
                .frame(width: 42, alignment: .leading)
            Text(order.sellerName)
                .font(.caption.bold())
                .lineLimit(1)
            Text(inGame ? "IN GAME" : "ONLINE")
                .font(.system(size: 8.5, weight: .heavy))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill((inGame ? Color.green : Color.orange).opacity(0.22)))
                .foregroundStyle(inGame ? .green : .orange)
            if order.quantity > 1 {
                Text("×\(order.quantity)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(isCopied ? "✓ Copied!" : "Copy /w") {
                onCopy()
            }
            .controlSize(.mini)
            .buttonStyle(.borderedProminent)
            .tint(isCopied ? .green : .accentColor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.22)))
    }
}

// MARK: - Sub-Tab 2: Easiest Mastery Rank-Up Advisor (Whole Profile)

private struct EasiestMasteryTab: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared

    @State private var query = ""
    @State private var sourceFilter = "All"
    @State private var category = "All"
    @State private var foundryFilter = FoundryFilter(enoughMasteryOnly: true)
    @State private var selectedID: String?

    private let sourceOptions = [
        "All",
        AcquisitionKind.readyToCraft.rawValue,
        AcquisitionKind.instantCredits.rawValue,
        AcquisitionKind.marketBlueprint.rawValue,
        AcquisitionKind.clanDojo.rawValue,
        AcquisitionKind.cheapOrClosePrime.rawValue,
        AcquisitionKind.bossOrMission.rawValue,
        AcquisitionKind.farmablePrime.rawValue
    ]

    private var recommendations: [MasteryRecommendation] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let playerMR = foundry.progress(using: store).rank
        return foundry.masteryRecommendations(store: store, inventory: inventory).filter { r in
            if !foundry.matchesFoundryFilter(r.equipment, filter: foundryFilter, playerMR: playerMR, inventory: inventory) {
                return false
            }
            if sourceFilter != "All" && r.kind.rawValue != sourceFilter { return false }
            if category != "All" && r.equipment.category != category { return false }
            if !q.isEmpty && !r.equipment.name.lowercased().contains(q) && !r.badgeText.lowercased().contains(q) {
                return false
            }
            return true
        }
    }

    var body: some View {
        let prog = foundry.progress(using: store)
        let plan = foundry.fastestPlanToNextRank(store: store, inventory: inventory)
        let recs = recommendations

        VStack(alignment: .leading, spacing: 6) {
            // Fastest Shopping List to Next MR
            if !plan.isEmpty {
                GroupBox("Fastest Path to \(prog.nextRankLabel) (\(prog.xpRemainingToNextRank.formatted()) XP needed)") {
                    VStack(alignment: .leading, spacing: 4) {
                        let summary = plan.prefix(6).map { "\($0.equipment.name) (\($0.badgeText), +\($0.remainingXP / 1000)k)" }.joined(separator: "  →  ")
                        Text(summary)
                            .font(.caption.bold())
                            .foregroundStyle(.yellow)
                            .lineLimit(2)
                        Text("Leveling tip: grab an Affinity Blessing in any Relay (Strata/Larunda), equip only the weapon(s) you're leveling, and run Sanctuary Onslaught or Sedna/Hydron in a public squad (shared Affinity gives 75% to your weapons!).")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(2)
                }
                .padding(.horizontal, 12)
            }

            HStack(spacing: 8) {
                TextField("Search item or source (e.g. Tenno Lab, Instant, Boss)…", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("How to get", selection: $sourceFilter) {
                    ForEach(sourceOptions, id: \.self) { Text($0).tag($0) }
                }
                .frame(width: 225)
                Picker("Type", selection: $category) {
                    ForEach(["All", "Warframes", "Primary", "Secondary", "Melee", "Sentinels", "Sentinel Weapons", "Pets", "Archwing", "Arch-Gun", "Arch-Melee", "Amps", "K-Drives", "Kitguns", "Railjack"], id: \.self) {
                        Text($0).tag($0)
                    }
                }
                .frame(width: 155)
            }
            .padding(.horizontal, 12)

            // T-028 Foundry Filters
            HStack(spacing: 12) {
                Toggle("Ready to build", isOn: $foundryFilter.readyToBuildOnly)
                Toggle("Enough MR", isOn: $foundryFilter.enoughMasteryOnly)
                Toggle("Used for crafting", isOn: $foundryFilter.usedForCraftingOnly)
                Toggle("★ Favourites", isOn: $foundryFilter.favoritesOnly)
                Toggle("Vaulted", isOn: $foundryFilter.vaultedOnly)
                Spacer()
            }
            .toggleStyle(.checkbox)
            .font(.caption)
            .padding(.horizontal, 12)

            HSplitView {
                List(recs, selection: $selectedID) { r in
                    let isFav = foundry.isFavorite(r.equipment.name)
                    HStack(spacing: 8) {
                        Button {
                            foundry.toggleMastered(r.equipment.name)
                        } label: {
                            Image(systemName: "circle").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        Button {
                            foundry.toggleFavorite(r.equipment.name)
                        } label: {
                            Image(systemName: isFav ? "star.fill" : "star")
                                .font(.caption)
                                .foregroundStyle(isFav ? .yellow : .secondary.opacity(0.6))
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(r.equipment.name).bold()
                                Badge(r.kind.rawValue.uppercased(), colorForKind(r.kind))
                                if !r.keepForCrafting.isEmpty {
                                    Badge("KEEP FOR CRAFT", .red)
                                }
                            }
                            Text("\(r.equipment.category) · MR \(r.equipment.masteryReq) · \(r.badgeText)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("+\(r.remainingXP.formatted()) XP")
                                .font(.caption.bold())
                                .foregroundStyle(r.remainingXP >= 6_000 ? .cyan : .yellow)
                            Text("Ease \(Int(r.easeScore.rounded()))")
                                .font(.caption2).monospacedDigit().foregroundStyle(.green)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minWidth: 460)

                Group {
                    if let sel = selectedID, let r = recs.first(where: { $0.id == sel }) {
                        HowToGetDetailPane(rec: r)
                    } else if let first = recs.first {
                        HowToGetDetailPane(rec: first)
                    } else {
                        Text("No unmastered items match your filter!")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 380)
            }
        }
    }

    private func colorForKind(_ k: AcquisitionKind) -> Color {
        switch k {
        case .readyToCraft, .instantCredits: return .green
        case .marketBlueprint, .clanDojo: return .cyan
        case .cheapOrClosePrime, .farmablePrime: return .yellow
        case .bossOrMission: return .mint
        case .vaultedPrime: return .orange
        case .specialOrAdversary: return .purple
        }
    }
}

private struct HowToGetDetailPane: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared
    let rec: MasteryRecommendation

    var body: some View {
        let eq = rec.equipment
        let comps = foundry.componentStatus(for: eq, inventory: inventory)
        let totals = foundry.craftingTotals(for: eq, inventory: inventory)
        let isFav = foundry.isFavorite(eq.name)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(eq.name).font(.title2.bold())
                        Text("\(eq.category) · Mastery Req \(eq.masteryReq) · +\(rec.remainingXP.formatted()) Mastery XP (Max Rank \(eq.maxRank))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        foundry.toggleFavorite(eq.name)
                    } label: {
                        Image(systemName: isFav ? "star.fill" : "star")
                            .foregroundStyle(isFav ? .yellow : .secondary)
                    }
                    .help(isFav ? "Remove from favourites" : "Add to favourites")
                    Button("Mark Mastered ✓") {
                        foundry.toggleMastered(eq.name)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if !rec.keepForCrafting.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                        Text("Don't sell \(eq.name) after hitting Rank 30! You still need it as a Foundry ingredient to craft: **\(rec.keepForCrafting.joined(separator: ", "))**.")
                            .font(.caption)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.20)))
                }

                GroupBox("How to get & master \(eq.name)") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(rec.howToSteps.enumerated()), id: \.offset) { i, step in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(i + 1).")
                                    .font(.callout.bold())
                                    .foregroundStyle(.yellow)
                                Text(step)
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(4)
                }

                if !comps.isEmpty {
                    Divider()
                    Text("Crafting Blueprint & Ingredients").font(.subheadline.bold())
                    if let bp = eq.bpCost {
                        Text("Blueprint price: \(bp.formatted()) Credits (Orbiter Market)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let buildCr = eq.buildPrice {
                        Text("Foundry build cost: \(buildCr.formatted()) Credits")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(comps, id: \.component.id) { entry in
                        let c = entry.component
                        let have = entry.owned
                        let isPrimeOrBP = c.name.contains("Prime") || c.name.contains("Blueprint")
                        HStack {
                            Text("• \(c.name) ×\(c.count)").font(.callout)
                            Spacer()
                            if isPrimeOrBP {
                                Text("Owned: \(have)")
                                    .font(.caption).monospacedDigit()
                                    .foregroundStyle(have >= c.count ? .green : .orange)
                            }
                            if let p = store.priceMap[c.name]?.plat ?? store.items[c.name]?.plat, p > 0 {
                                Text(fmtPlat(p)).font(.caption).foregroundStyle(.yellow)
                            }
                        }
                    }

                    // T-028 Crafting Tree Totals Footer
                    GroupBox("Crafting Tree Totals") {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("BPs / Parts needed").font(.caption2).foregroundStyle(.secondary)
                                Text("\(totals.blueprintsNeeded)").font(.callout.bold())
                                    .foregroundStyle(totals.blueprintsNeeded == 0 ? .green : .orange)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Resources").font(.caption2).foregroundStyle(.secondary)
                                Text("\(totals.resourcesNeeded)").font(.callout.bold())
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Total Credits").font(.caption2).foregroundStyle(.secondary)
                                Text("\(totals.totalCredits.formatted()) Cr").font(.callout.bold()).foregroundStyle(.yellow)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Build time (min – max)").font(.caption2).foregroundStyle(.secondary)
                                let minStr = FoundryCraftingTotals.formatDuration(totals.minBuildTimeSeconds)
                                let maxStr = FoundryCraftingTotals.formatDuration(totals.maxBuildTimeSeconds)
                                Text(minStr == maxStr ? minStr : "\(minStr) – \(maxStr)")
                                    .font(.callout.bold()).foregroundStyle(.cyan)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                    .padding(.top, 4)
                }

                HStack(spacing: 10) {
                    if let wiki = eq.wikiURL, let u = URL(string: wiki) {
                        Button("Open Warframe Wiki") { NSWorkspace.shared.open(u) }
                    }
                    if eq.isPrime {
                        Button("Check Set on warframe.market") {
                            let row = PriceRow(name: "\(eq.name) Set", plat: nil, volume: nil, ducats: nil)
                            NSWorkspace.shared.open(row.marketURL)
                        }
                    }
                }
                .padding(.top, 4)
            }
            .padding(12)
        }
    }
}

// MARK: - Sub-Tab 3: Whole Profile Checklist

private struct WholeProfileChecklistTab: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var foundry = FoundryStore.shared
    @ObservedObject private var inventory = InventoryStore.shared
    @State private var query = ""
    @State private var category = "All"
    @State private var filter = 0 // 0: All, 1: Unmastered, 2: Mastered
    @State private var foundryFilter = FoundryFilter()

    private let categories = ["All", "Warframes", "Primary", "Secondary", "Melee", "Sentinels", "Sentinel Weapons", "Pets", "Archwing", "Arch-Gun", "Arch-Melee", "Amps", "K-Drives", "Kitguns", "Railjack"]

    private var items: [MasteryEquipment] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let playerMR = foundry.progress(using: store).rank
        return foundry.catalogue.filter { eq in
            if category != "All" && eq.category != category { return false }
            if !q.isEmpty && !eq.name.lowercased().contains(q) { return false }
            let m = foundry.isMastered(eq.name)
            if filter == 1 && m { return false }
            if filter == 2 && !m { return false }
            return foundry.matchesFoundryFilter(eq, filter: foundryFilter, playerMR: playerMR, inventory: inventory)
        }
    }

    var body: some View {
        let visible = items
        VStack(alignment: .leading, spacing: 6) {
            // Category Breakdown Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(categories.dropFirst(), id: \.self) { cat in
                        let allCat = foundry.catalogue.filter { $0.category == cat }
                        let doneCat = allCat.filter { foundry.isMastered($0.name) }.count
                        Button {
                            category = (category == cat) ? "All" : cat
                        } label: {
                            Text("\(cat): \(doneCat)/\(allCat.count)")
                                .font(.caption.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(category == cat ? Color.accentColor.opacity(0.4) : Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }

            HStack {
                TextField("Search all \(foundry.catalogue.count) Warframes, weapons & companions…", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("", selection: $filter) {
                    Text("All (\(foundry.catalogue.count))").tag(0)
                    Text("Unmastered").tag(1)
                    Text("Mastered").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
                if !visible.isEmpty && !query.isEmpty {
                    Button("Mark Shown Mastered") {
                        foundry.markBulk(visible.map(\.name), mastered: true)
                    }
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 12)

            // T-028 Foundry Filters
            HStack(spacing: 12) {
                Toggle("Ready to build", isOn: $foundryFilter.readyToBuildOnly)
                Toggle("Enough MR", isOn: $foundryFilter.enoughMasteryOnly)
                Toggle("Used for crafting", isOn: $foundryFilter.usedForCraftingOnly)
                Toggle("★ Favourites", isOn: $foundryFilter.favoritesOnly)
                Toggle("Vaulted", isOn: $foundryFilter.vaultedOnly)
                Spacer()
                if foundryFilter != FoundryFilter() {
                    Button("Reset") { foundryFilter = FoundryFilter() }
                        .controlSize(.mini)
                }
            }
            .toggleStyle(.checkbox)
            .font(.caption)
            .padding(.horizontal, 12)

            List(visible) { eq in
                let isM = foundry.isMastered(eq.name)
                let isFav = foundry.isFavorite(eq.name)
                let pRank = foundry.partialRanks[eq.name]
                HStack {
                    Button {
                        foundry.toggleMastered(eq.name)
                    } label: {
                        Image(systemName: isM ? "checkmark.seal.fill" : "circle")
                            .foregroundStyle(isM ? .yellow : .secondary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        foundry.toggleFavorite(eq.name)
                    } label: {
                        Image(systemName: isFav ? "star.fill" : "star")
                            .font(.caption)
                            .foregroundStyle(isFav ? .yellow : .secondary.opacity(0.6))
                    }
                    .buttonStyle(.plain)

                    Text(eq.name).bold()
                    if eq.isPrime { Badge("PRIME", .yellow) }
                    if eq.vaulted { Badge("VAULTED", .orange) }
                    if let pRank, !isM { Badge("RANK \(pRank)/\(eq.maxRank)", .cyan) }
                    if !eq.usedToCraft.isEmpty && !isM {
                        Badge("CRAFTS \(eq.usedToCraft.joined(separator: ", "))", .orange)
                    }
                    Spacer()
                    Text("\(eq.category) · MR \(eq.masteryReq) · \(eq.masteryXP.formatted()) XP")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
