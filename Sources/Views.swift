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

// MARK: - Menu bar

struct MenuContent: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var engine: Engine
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        if let r = updater.available {
            Button("Update available: \(r.tag)…") { ControlPanel.shared.showUpdates() }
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
        Button("Scan screen now (rewards or relics)   ⌃⌥R") { engine.scan(auto: false) }
        Toggle("Auto-scan when rewards appear", isOn: $engine.autoScan)
        Toggle("Live relic labels", isOn: $engine.liveRelics)
        Picker("Recommend", selection: $engine.pickMode) {
            ForEach(PickMode.allCases) { Text($0.short).tag($0) }
        }
        Button("Open RelicLens panel   ⌃⌥O") { ControlPanel.shared.show() }
        Button("Refresh prices") { Task { await store.refresh() } }
        Divider()
        Button("Quit RelicLens") { NSApp.terminate(nil) }
    }
}

// MARK: - Main window

struct MainView: View {
    var body: some View {
        TabView {
            RelicsView().tabItem { Text("Relics") }
            PricesView().tabItem { Text("Prices") }
            LastScanView().tabItem { Text("Last scan") }
            SettingsView().tabItem { Text("Settings") }
        }
        .padding(8)
        .frame(minWidth: 760, minHeight: 520)
    }
}

enum RelicSort: String, CaseIterable, Identifiable {
    case radiant = "Radiant value"
    case intact = "Intact value"
    case share = "Radshare value"
    case name = "Name"
    var id: String { rawValue }
}

struct RelicsView: View {
    @EnvironmentObject var store: DataStore
    @State private var query = ""
    @State private var sort: RelicSort = .radiant
    @State private var hideVaulted = false
    @State private var selection: String?

    private var filtered: [Relic] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var list = store.relics.filter { r in
            if hideVaulted && r.vaulted { return false }
            if q.isEmpty { return true }
            if r.id.lowercased().contains(q) { return true }
            return r.drops.contains { $0.name.lowercased().contains(q) }
        }
        switch sort {
        case .name: break
        case .intact: list.sort { store.ev($0, .intact) > store.ev($1, .intact) }
        case .radiant: list.sort { store.ev($0, .radiant) > store.ev($1, .radiant) }
        case .share: list.sort { store.evShare($0, .radiant) > store.evShare($1, .radiant) }
        }
        return list
    }

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 6) {
                TextField("Search a relic (Axi A1) or an item (Nikana Prime)", text: $query)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Picker("Sort", selection: $sort) {
                        ForEach(RelicSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .frame(width: 210)
                    Toggle("Hide vaulted", isOn: $hideVaulted)
                }
                List(filtered, selection: $selection) { r in
                    HStack {
                        Text(r.id).bold()
                        if r.vaulted { Badge("VAULTED", .orange) }
                        Spacer()
                        Text(String(format: "%.1f", sortValue(r)))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(minWidth: 300)

            Group {
                if let id = selection, let r = store.relicByID[id] {
                    RelicDetail(relic: r)
                } else {
                    Text("Pick a relic to see what's in it and what it's worth")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 420)
        }
    }

    private func sortValue(_ r: Relic) -> Double {
        switch sort {
        case .intact: return store.ev(r, .intact)
        case .share: return store.evShare(r, .radiant)
        default: return store.ev(r, .radiant)
        }
    }
}

struct RelicDetail: View {
    @EnvironmentObject var store: DataStore
    let relic: Relic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(relic.id) Relic").font(.title2.bold())
                    if relic.vaulted { Badge("VAULTED", .orange) }
                    Spacer()
                    if let p = store.relicPrice(relic) {
                        Text("Relic sells for ~\(fmtPlat(p))").foregroundStyle(.secondary)
                    }
                }

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text("Rarity").bold()
                        Text("Item").bold()
                        Text("Plat").bold()
                        Text("Ducats").bold()
                        Text("Sold 48h").bold()
                        Text("Int").bold()
                        Text("Exc").bold()
                        Text("Fla").bold()
                        Text("Rad").bold()
                    }
                    Divider()
                    ForEach(relic.drops, id: \.self) { d in
                        let it = store.items[d.name]
                        GridRow {
                            Text(d.rarity.label).foregroundStyle(d.rarity.color)
                            Text(d.name)
                            Text(fmtPlat(it?.plat)).monospacedDigit()
                            Text(it?.ducats.map(String.init) ?? "–").monospacedDigit()
                            Text(it?.volume.map(String.init) ?? "–").monospacedDigit()
                            ForEach(Refinement.allCases) { r in
                                Text(pct(r.chance(d.rarity))).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Divider()
                Text("Average plat per crack").font(.headline)
                HStack(spacing: 22) {
                    ForEach(Refinement.allCases) { r in
                        VStack {
                            Text(r.label).font(.caption)
                            Text(String(format: "%.1f", store.ev(relic, r))).font(.title3.bold()).monospacedDigit()
                        }
                    }
                    VStack {
                        Text("Radshare (4×)").font(.caption)
                        Text(String(format: "%.1f", store.evShare(relic, .radiant))).font(.title3.bold()).monospacedDigit()
                            .foregroundStyle(.yellow)
                    }
                }
                Text("Solo values assume you keep your own drop. Radshare is four players cracking radiant copies and you taking the best of the four.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }
}

struct PricesView: View {
    @EnvironmentObject var store: DataStore
    @State private var query = ""

    var body: some View {
        let rows = store.searchPrices(query)
        VStack(alignment: .leading, spacing: 6) {
            TextField("Search any prime part or set (e.g. rhino prime set)", text: $query)
                .textFieldStyle(.roundedBorder)
            Table(rows) {
                TableColumn("Item") { (r: PriceRow) in Text(r.name) }
                TableColumn("Plat (avg)") { (r: PriceRow) in Text(fmtPlat(r.plat)).monospacedDigit() }
                    .width(90)
                TableColumn("Sold 48h") { (r: PriceRow) in Text(r.volume.map(String.init) ?? "–").monospacedDigit() }
                    .width(70)
                TableColumn("Ducats") { (r: PriceRow) in Text(r.ducats.map(String.init) ?? "–").monospacedDigit() }
                    .width(60)
                TableColumn("") { (r: PriceRow) in
                    Button("Live orders") { NSWorkspace.shared.open(r.marketURL) }
                }
                .width(90)
            }
            Text("Prices are warframe.market averages from WFInfo's public feed, refreshed every 2 hours. Check live orders before a big trade.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(6)
    }
}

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

struct SettingsView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var store: DataStore

    var body: some View {
        Form {
            Section("Scanning") {
                Toggle("Auto-scan when the reward screen appears", isOn: $engine.autoScan)
                Stepper("Overlay stays up for \(Int(engine.overlaySeconds)) seconds",
                        value: $engine.overlaySeconds, in: 5...60, step: 5)
                LabeledContent("Manual hotkey", value: "Control-Option-R (reward screen or relic picker)")
                LabeledContent("Warframe log") {
                    Text(engine.logPathDisplay).textSelection(.enabled).lineLimit(2)
                }
                LabeledContent("Status", value: engine.watchStatus)
                Button("Find EE.log again") { engine.restartWatcher() }
            }
            Section("Screen Recording permission") {
                LabeledContent("Status", value: engine.hasScreenAccess ? "Allowed" : "Not allowed yet")
                HStack {
                    Button("Ask for permission") { engine.requestScreenAccess() }
                    Button("Open Privacy settings") { engine.openPrivacySettings() }
                }
                Text("After you allow it, quit and reopen RelicLens.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Price data") {
                LabeledContent("Status", value: store.statusText)
                Button("Refresh now") { Task { await store.refresh() } }
            }
            Section("Fair play") {
                Text("RelicLens only reads Warframe's EE.log text file and takes screenshots, like WFInfo does on Windows. It never touches the game's memory, never injects anything and never presses keys for you.")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
    }
}
