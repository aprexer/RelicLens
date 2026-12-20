// Menu bar content, Relic browser (with ducat sorting & where-to-farm locations),
// Prices browser (with live warframe.market top orders & macOS price alerts), and Last scan tab.

import SwiftUI
import AppKit

struct Badge: View {
    let text: String
    let color: Color
    init(_ text: String, _ color: Color) {
        self.text = text
        self.color = color
    }
    var body: some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.25))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

func copyToClipboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

// MARK: - Menu bar

struct MenuContent: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var trades = TradeStore.shared

    var body: some View {
        if let r = updater.available {
            Button("Update available: \(r.tag)…") { ControlPanel.shared.showUpdates() }
            Divider()
        }
        let waitingTrades = trades.pendingConfirmations.count + trades.unconfirmedTrades.count
        if waitingTrades > 0 {
            Button("Review \(waitingTrades) pending trade/listing confirmation(s)…") {
                PanelState.shared.tab = .trades
                ControlPanel.shared.show()
            }
            Divider()
        }
        Text(store.statusText)
        Text(engine.watchStatus)
        if !engine.hasScreenAccess {
            Text("⚠︎ Screen Recording permission needed")
        }
        if let s = engine.lastScanSummary {
            Text(s)
        }
        Divider()
        Button("Scan screen now   ⌃⌥R") { engine.scan(auto: false) }
        Button("Scan inventory page") { engine.scanInventoryPage(replaceExisting: false) }
        Button("Scan riven / reroll") { engine.scanRivenScreen() }
        Divider()
        Toggle("Auto-scan when rewards appear", isOn: $engine.autoScan)
        Toggle("Live relic labels", isOn: $engine.liveRelics)
        Toggle("Top status HUD bar   ⌃⌥H", isOn: $engine.showStatusHUD)
        Picker("Recommend", selection: $engine.pickMode) {
            ForEach(PickMode.allCases) { Text($0.short).tag($0) }
        }
        Button("Open RelicLens panel   ⌃⌥O") { ControlPanel.shared.show() }
        Button("Refresh prices & drop tables") {
            Task {
                await store.refresh()
                await store.refreshDropTables()
            }
        }
        Divider()
        Button("Quit RelicLens") { NSApp.terminate(nil) }
    }
}

// MARK: - Relics Browser (Phase 1: Ducats + Where to Farm)

@MainActor
func liveRelicPlannerContext(_ store: DataStore) -> RelicPlannerContext {
    let inventory = InventoryStore.shared
    let foundry = FoundryStore.shared
    var setByPart: [String: String] = [:]
    for set in store.sets { for part in set.parts { setByPart[part.name] = set.id } }
    let items = store.items
    return RelicPlannerContext(
        plat: { items[$0]?.plat ?? 0 },
        ducats: { Double(items[$0]?.ducats ?? 0) },
        ownedItem: { inventory.ownedCount(for: $0) },
        ownedRelic: { inventory.ownedCount(for: "\($0) Relic") },
        setForPart: { setByPart[$0] },
        isMastered: { foundry.isMastered($0) })
}

struct RelicsView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var inventory = InventoryStore.shared
    @ObservedObject private var foundry = FoundryStore.shared
    @State private var query = ""
    @State private var filter = RelicPlannerFilter()
    @State private var selection: String?

    private func filtered(_ ctx: RelicPlannerContext) -> [Relic] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = store.relics.filter { r in
            guard RelicPlanner.matches(r, filter: filter, ctx: ctx) else { return false }
            if q.isEmpty { return true }
            if r.id.lowercased().contains(q) { return true }
            if r.drops.contains(where: { $0.name.lowercased().contains(q) }) { return true }
            return store.farmLocations(for: r.id).contains { $0.place.lowercased().contains(q) }
        }
        return RelicPlanner.sorted(list, sort: engine.plannerSort, ref: engine.plannerRefinement, squad: engine.plannerSquad, ctx: ctx)
    }

    var body: some View {
        let _ = foundry.mastered.count
        let ctx = liveRelicPlannerContext(store)
        let list = filtered(ctx)
        HSplitView {
            VStack(alignment: .leading, spacing: 6) {
                TextField("Search relic (Axi A1), drop (Nikana Prime) or mission (Apollo)", text: $query)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Picker("Sort", selection: $engine.plannerSort) {
                        ForEach(RelicPlannerSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .frame(width: 260)
                    Spacer()
                }
                HStack {
                    Picker("", selection: $engine.plannerRefinement) {
                        ForEach(Refinement.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                    .help("Refinement used for the values (also drives the in-game relic recommendation list)")
                    Picker("Squad", selection: $engine.plannerSquad) {
                        ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .frame(width: 110)
                    .help("How many people in your squad crack this same relic. You take the best reward.")
                    Spacer()
                }
                HStack(spacing: 10) {
                    Toggle("Only owned", isOn: $filter.onlyOwned)
                    Toggle("10+ copies", isOn: $filter.tenOrMore)
                    Toggle("Hide vaulted", isOn: $filter.hideVaulted)
                    Toggle("Hide all-owned", isOn: $filter.hideAllRewardsOwned)
                        .help("Hide relics where you already own or have mastered every Prime part")
                }
                .toggleStyle(.checkbox)
                .font(.caption)
                List(list, selection: $selection) { r in
                    HStack {
                        Text(r.id).bold()
                        if r.vaulted { Badge("VAULTED", .orange) }
                        let owned = ctx.ownedRelic(r.id)
                        if owned > 0 { Text("×\(owned)").font(.caption).foregroundStyle(.cyan) }
                        Spacer()
                        Text(RelicPlanner.label(r, sort: engine.plannerSort, ref: engine.plannerRefinement, squad: engine.plannerSquad, ctx: ctx))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\(list.count) relics · values are the expected best reward when \(engine.plannerSquad == 1 ? "you crack it alone" : "\(engine.plannerSquad) players crack it")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 340)

            Group {
                if let id = selection, let r = store.relicByID[id] {
                    RelicDetail(relic: r, squad: engine.plannerSquad, refinement: engine.plannerRefinement)
                } else {
                    Text("Pick a relic to see its drops, plat/ducat value, and where to farm it")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 440)
        }
    }
}

struct RelicDetail: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var inventory = InventoryStore.shared
    @ObservedObject private var foundry = FoundryStore.shared
    let relic: Relic
    var squad: Int = 4
    var refinement: Refinement = .radiant

    var body: some View {
        let farms = store.farmLocations(for: relic.id)
        let ctx = liveRelicPlannerContext(store)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(relic.id) Relic").font(.title2.bold())
                    if relic.vaulted {
                        Badge("VAULTED", .orange)
                    } else {
                        Badge("IN DROPS", .green)
                    }
                    let ownedRelics = inventory.ownedCount(for: "\(relic.id) Relic")
                    if ownedRelics > 0 {
                        Badge("OWNED ×\(ownedRelics)", .cyan)
                    }
                    Spacer()
                    if let p = store.relicPrice(relic) {
                        Text("Relic sells for ~\(fmtPlat(p))").foregroundStyle(.secondary)
                    }
                }

                Grid(alignment: .leading, horizontalSpacing: 11, verticalSpacing: 6) {
                    GridRow {
                        Text("Rarity").bold()
                        Text("Item").bold()
                        Text("Own").bold()
                        Text("Plat").bold()
                        Text("Ducats").bold()
                        Text("Sold 48h").bold()
                        Text("Int").bold()
                        Text("Rad").bold()
                        Text("≥1 (\(squad)×)").bold()
                            .help("Chance at least one of the \(squad) cracks gives this, at \(refinement.label)")
                    }
                    Divider()
                    ForEach(relic.drops, id: \.self) { d in
                        let it = store.items[d.name]
                        let owned = inventory.ownedCount(for: d.name)
                        GridRow {
                            Text(d.rarity.label).foregroundStyle(d.rarity.color)
                            Text(d.name)
                            Text(owned > 0 ? "×\(owned)" : "–").monospacedDigit().foregroundStyle(owned > 0 ? .cyan : .secondary)
                            Text(fmtPlat(it?.plat)).monospacedDigit()
                            Text(it?.ducats.map(String.init) ?? "–").monospacedDigit()
                            Text(it?.volume.map(String.init) ?? "–").monospacedDigit()
                            Text(pct(Refinement.intact.chance(d.rarity))).monospacedDigit().foregroundStyle(.secondary)
                            Text(pct(Refinement.radiant.chance(d.rarity))).monospacedDigit().foregroundStyle(.secondary)
                            Text(pct(RelicPlanner.atLeastOne(refinement.chance(d.rarity), squad: squad))).monospacedDigit()
                        }
                    }
                }

                Divider()
                Text("Average value per crack").font(.headline)
                HStack(spacing: 20) {
                    ForEach(Refinement.allCases) { r in
                        VStack(spacing: 2) {
                            Text(r.label).font(.caption)
                            Text(String(format: "%.1fp", store.ev(relic, r))).font(.title3.bold()).monospacedDigit()
                            Text(String(format: "%.0f duc", store.evDucats(relic, r)))
                                .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    VStack(spacing: 2) {
                        Text("\(refinement.label), squad \(squad)").font(.caption)
                        Text(String(format: "%.1fp", RelicPlanner.value(relic, refinement, squad: squad, ducats: false, ctx: ctx)))
                            .font(.title3.bold()).monospacedDigit()
                            .foregroundStyle(.yellow)
                        Text(String(format: "%.0f duc", RelicPlanner.value(relic, refinement, squad: squad, ducats: true, ctx: ctx)))
                            .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Text(String(format: "Refining Intact → Radiant (100 Void Traces) adds %.1fp or %.0f ducats at squad %d.",
                            RelicPlanner.upgradeGainPer100Traces(relic, squad: squad, ducats: false, ctx: ctx),
                            RelicPlanner.upgradeGainPer100Traces(relic, squad: squad, ducats: true, ctx: ctx), squad))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Average value per crack is one player alone. The squad value assumes everyone cracks this relic and you take the best reward. Prices are warframe.market averages from the WFInfo feed.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Divider()
                HStack {
                    Text("Where to farm").font(.headline)
                    Spacer()
                    Text(farms.isEmpty ? "" : "\(farms.count) mission/bounty drops")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if farms.isEmpty {
                    Text(relic.vaulted
                         ? "Vaulted relic — not in current mission drop tables (available via Prime Resurgence / Varzia or player trading)."
                         : "No drop locations loaded yet. Click 'Refresh prices & drops' in Overlay settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(farms.prefix(25)) { src in
                        HStack {
                            Text(src.place).font(.callout)
                            if let ref = src.refinement {
                                Badge(ref.uppercased(), .yellow)
                            }
                            Spacer()
                            Text(src.rarity).font(.caption).foregroundStyle(.secondary)
                            Text(String(format: "%.2f%%", src.chance))
                                .font(.callout.bold())
                                .monospacedDigit()
                                .frame(width: 66, alignment: .trailing)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .padding()
        }
    }
}

// MARK: - Prices Tab (Phase 1: Live Top Orders + Price Alerts + Quick List)

struct PricesView: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject private var alerts = AlertStore.shared
    @State private var query = ""
    @State private var selectedItemName: String?
    @State private var showAlertsPopover = false

    var body: some View {
        let rows = store.searchPrices(query)
        HSplitView {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("Search any prime part, relic or set (e.g. nikana prime set)", text: $query)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        showAlertsPopover.toggle()
                    } label: {
                        Label("Alerts (\(alerts.alerts.count))", systemImage: alerts.alerts.isEmpty ? "bell" : "bell.badge.fill")
                    }
                    .popover(isPresented: $showAlertsPopover) {
                        PriceAlertsSheet(defaultItem: selectedItemName)
                            .frame(width: 420, height: 360)
                    }
                }

                Table(rows, selection: $selectedItemName) {
                    TableColumn("Item") { (r: PriceRow) in Text(r.name) }
                    TableColumn("Plat (avg)") { (r: PriceRow) in Text(fmtPlat(r.plat)).monospacedDigit() }
                        .width(86)
                    TableColumn("Sold 48h") { (r: PriceRow) in Text(r.volume.map(String.init) ?? "–").monospacedDigit() }
                        .width(66)
                    TableColumn("Ducats") { (r: PriceRow) in Text(r.ducats.map(String.init) ?? "–").monospacedDigit() }
                        .width(55)
                }

                Text("Select any item to view live warframe.market top 5 buy & sell orders, set a price alert, or list it for sale.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 430)

            Group {
                if let name = selectedItemName {
                    LiveOrdersPane(itemName: name)
                } else {
                    Text("Select an item on the left to load live warframe.market orders")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 340)
        }
        .padding(6)
    }
}

struct LiveOrdersPane: View {
    let itemName: String
    @ObservedObject private var alerts = AlertStore.shared
    @State private var top: TopOrdersResult?
    @State private var isLoading = false
    @State private var errorMsg: String?
    @State private var copiedOrderID: String?
    @State private var alertTarget = ""
    @State private var alertDirection: AlertDirection = .atLeast

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(itemName).font(.headline)
                        Text("Live online / in-game orders from warframe.market")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await fetch(force: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }

                HStack(spacing: 8) {
                    Button("List for sale…") {
                        ControlPanel.shared.openMarketListing(for: itemName)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Open on warframe.market") {
                        let row = PriceRow(name: itemName, plat: nil, volume: nil, ducats: nil)
                        NSWorkspace.shared.open(row.marketURL)
                    }
                }

                Divider()

                if isLoading && top == nil {
                    ProgressView("Loading live orders…").frame(maxWidth: .infinity)
                } else if let errorMsg {
                    Text(errorMsg).font(.caption).foregroundStyle(.orange)
                } else if let top {
                    OrderSectionView(title: "Lowest online sellers (Buy now)",
                                     emptyText: "No online sellers right now.",
                                     orders: top.sell,
                                     itemName: itemName,
                                     copiedID: $copiedOrderID)
                    Divider()
                    OrderSectionView(title: "Highest online buyers (Instant sell)",
                                     emptyText: "No online buyers right now.",
                                     orders: top.buy,
                                     itemName: itemName,
                                     copiedID: $copiedOrderID)
                }

                Divider()
                Text("Create Mac price alert").font(.subheadline.bold())
                HStack {
                    Picker("", selection: $alertDirection) {
                        Text("≥ At least").tag(AlertDirection.atLeast)
                        Text("≤ At most").tag(AlertDirection.atMost)
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    TextField("Plat", text: $alertTarget)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                    Button("Add alert") {
                        if let p = Double(alertTarget), p > 0 {
                            alerts.add(itemName: itemName, targetPlat: p, direction: alertDirection)
                            alertTarget = ""
                        }
                    }
                    .disabled(Double(alertTarget) == nil)
                }
            }
            .padding(10)
        }
        .task(id: itemName) {
            await fetch(force: false)
        }
    }

    private func fetch(force: Bool) async {
        isLoading = true
        errorMsg = nil
        do {
            top = try await MarketStore.shared.topOrders(for: itemName, forceRefresh: force)
        } catch {
            errorMsg = error.localizedDescription
        }
        isLoading = false
    }
}

private struct OrderSectionView: View {
    let title: String
    let emptyText: String
    let orders: [MarketOrder]
    let itemName: String
    @Binding var copiedID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.bold())
            if orders.isEmpty {
                Text(emptyText).font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(orders) { o in
                    HStack(spacing: 8) {
                        Text("\(o.platinum)p")
                            .font(.callout.bold())
                            .monospacedDigit()
                            .foregroundStyle(.yellow)
                            .frame(width: 48, alignment: .leading)
                        Text("×\(o.quantity)")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 30, alignment: .leading)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(o.sellerName).font(.callout).lineLimit(1)
                            Text("\(o.sellerStatus) · ★\(o.sellerReputation)")
                                .font(.caption2)
                                .foregroundStyle(o.sellerStatus == "ingame" ? .green : .cyan)
                        }
                        Spacer()
                        Button(copiedID == o.id ? "Copied!" : "Copy /w") {
                            copyToClipboard(o.whisperText(itemName: itemName))
                            copiedID = o.id
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

struct PriceAlertsSheet: View {
    let defaultItem: String?
    @ObservedObject private var alerts = AlertStore.shared
    @State private var itemName = ""
    @State private var targetPlat = ""
    @State private var direction: AlertDirection = .atLeast

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Price Alerts (macOS Notifications)").font(.headline)
            Text("Checked on every 2-hour price refresh and whenever you view an item's live orders.")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                TextField("Exact item name (e.g. Nikana Prime Set)", text: $itemName)
                    .textFieldStyle(.roundedBorder)
                Picker("", selection: $direction) {
                    Text("≥").tag(AlertDirection.atLeast)
                    Text("≤").tag(AlertDirection.atMost)
                }
                .labelsHidden()
                .frame(width: 56)
                TextField("Plat", text: $targetPlat)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                Button("Add") {
                    let trimmed = itemName.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty, let p = Double(targetPlat), p > 0 {
                        alerts.add(itemName: trimmed, targetPlat: p, direction: direction)
                        targetPlat = ""
                    }
                }
                .disabled(itemName.trimmingCharacters(in: .whitespaces).isEmpty || Double(targetPlat) == nil)
            }

            if alerts.alerts.isEmpty {
                Text("No price alerts set yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(alerts.alerts) { a in
                        HStack {
                            Toggle("", isOn: Binding(
                                get: { a.enabled },
                                set: { _ in alerts.toggle(id: a.id) }
                            ))
                            .labelsHidden()
                            VStack(alignment: .leading) {
                                Text("\(a.itemName) \(a.direction.symbol) \(fmtPlat(a.targetPlat))")
                                    .font(.callout.bold())
                                if let last = a.lastTriggeredPlat {
                                    Text("Last triggered at \(fmtPlat(last))")
                                        .font(.caption2).foregroundStyle(.green)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                alerts.remove(id: a.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(12)
        .onAppear {
            if itemName.isEmpty, let defaultItem { itemName = defaultItem }
        }
    }
}

// MARK: - Last scan

struct LastScanView: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Scan now") { engine.scan(auto: false) }
                Text(engine.lastScanInfo).foregroundStyle(.secondary)
                Spacer()
                Button("Show debug files") { NSWorkspace.shared.open(Debug.folder) }
            }
            if !engine.lastMatches.isEmpty {
                ForEach(engine.lastMatches) { m in
                    HStack {
                        Text(m.item.name)
                        Spacer()
                        Text(fmtPlat(m.item.plat)).monospacedDigit()
                        Text("\(m.item.ducats.map(String.init) ?? "–") ducats").monospacedDigit()
                        Text(String(format: "match %.0f%%", m.score * 100)).foregroundStyle(.secondary)
                    }
                }
                Divider()
            }
            Text("Text read from the screen").font(.headline)
            ScrollView {
                Text(engine.lastOCRText.isEmpty ? "Nothing yet" : engine.lastOCRText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(8)
    }
}
