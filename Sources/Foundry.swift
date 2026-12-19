// Phase 6 Foundry helper, crafting trees, and Profile-scan Mastery helper.
// Uses WFCD's public warframe-items category feeds (never calls private DE profile APIs).

import Foundation

struct CraftingComponent: Codable, Hashable, Sendable, Identifiable {
    var id: String { name }
    let name: String
    let count: Int
}

struct MasteryEquipment: Codable, Hashable, Sendable, Identifiable {
    var id: String { name }
    let name: String
    let category: String        // "Warframes", "Primary", "Secondary", "Melee", "Archwing", "Companions"
    let masteryReq: Int
    let maxRank: Int            // 30 (or 40 for Kuva/Tenet/Coda/Paracesis/Necramech)
    let buildPrice: Int?
    let isPrime: Bool
    let components: [CraftingComponent]

    var masteryXP: Int {
        let perRank: Int
        switch category {
        case "Warframes", "Archwing", "Sentinels", "Pets", "Companions":
            perRank = 200
        default:
            perRank = 100
        }
        return perRank * maxRank
    }
}

struct MasteryRankProgress: Equatable, Sendable {
    let rank: Int               // 0..30, or 31+ for Legendary 1+
    let rankLabel: String       // e.g. "MR 24" or "Legendary 4"
    let earnedXP: Int
    let totalAvailableXP: Int
    let xpIntoCurrentRank: Int
    let xpNeededForNextRank: Int
    let masteredCount: Int
    let totalCount: Int
}

enum MasteryMath {
    /// Cumulative Mastery XP needed to reach `rank` (MR 1..30 = 2500 * r^2; LR 1+ = +147,500 each).
    static func xpRequired(forRank rank: Int) -> Int {
        if rank <= 0 { return 0 }
        if rank <= 30 { return 2_500 * rank * rank }
        return 2_250_000 + (rank - 30) * 147_500
    }

    static func rank(forXP xp: Int) -> (rank: Int, label: String, intoRank: Int, spanForNext: Int) {
        let safeXP = max(0, xp)
        var r = 0
        while xpRequired(forRank: r + 1) <= safeXP && r < 60 {
            r += 1
        }
        let floorXP = xpRequired(forRank: r)
        let nextXP = xpRequired(forRank: r + 1)
        let label = r > 30 ? "Legendary \(r - 30)" : "MR \(r)"
        return (r, label, safeXP - floorXP, nextXP - floorXP)
    }

    /// Parses one WFCD `warframe-items` category JSON file into masterable equipment entries.
    static func parseCategoryJSON(_ data: Data, categoryLabel: String) -> [MasteryEquipment] {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }
        var out: [MasteryEquipment] = []
        for item in arr {
            guard let name = item["name"] as? String, !name.isEmpty else { continue }
            if let masterable = item["masterable"] as? Bool, !masterable { continue }
            if name.hasPrefix("<") { continue }

            let mr = (item["masteryReq"] as? Int) ?? ((item["masteryReq"] as? NSNumber)?.intValue ?? 0)
            let buildPrice = (item["buildPrice"] as? Int) ?? (item["buildPrice"] as? NSNumber)?.intValue
            let maxLvl = (item["maxLevelCap"] as? Int)
                ?? (isRank40Equipment(name) ? 40 : 30)

            var comps: [CraftingComponent] = []
            if let rawComps = item["components"] as? [[String: Any]] {
                for c in rawComps {
                    let count = max(1, (c["itemCount"] as? Int) ?? ((c["itemCount"] as? NSNumber)?.intValue ?? 1))
                    if let cName = c["name"] as? String, !cName.isEmpty {
                        let resolved = resolveComponentName(itemName: name, category: categoryLabel, rawPart: cName)
                        comps.append(CraftingComponent(name: resolved, count: count))
                    } else if let uName = c["uniqueName"] as? String,
                              let parsed = humanizeUniqueComponent(uName, ownerName: name, category: categoryLabel) {
                        comps.append(CraftingComponent(name: parsed, count: count))
                    }
                }
            }

            out.append(MasteryEquipment(name: name,
                                        category: categoryLabel,
                                        masteryReq: mr,
                                        maxRank: maxLvl,
                                        buildPrice: buildPrice,
                                        isPrime: name.contains("Prime"),
                                        components: comps))
        }
        return out
    }

    private static func isRank40Equipment(_ name: String) -> Bool {
        name == "Paracesis"
            || name.hasPrefix("Kuva ")
            || name.hasPrefix("Tenet ")
            || name.hasPrefix("Coda ")
            || name == "Voidrig"
            || name == "Bonewidow"
    }

    private static func resolveComponentName(itemName: String, category: String, rawPart: String) -> String {
        if rawPart == "Blueprint" { return "\(itemName) Blueprint" }
        let simpleParts: Set<String> = [
            "Chassis", "Neuroptics", "Systems", "Barrel", "Receiver", "Stock", "Blade", "Hilt",
            "Handle", "Gauntlet", "Link", "String", "Grip", "Upper Limb", "Lower Limb", "Pouch",
            "Stars", "Boot", "Disc", "Guard", "Head", "Ornament", "Carapace", "Cerebrum",
            "Harness", "Wings", "Chain", "Buckle", "Band", "Subcortex"
        ]
        if simpleParts.contains(rawPart) {
            return DataStore.canonical("\(itemName) \(rawPart)", category)
        }
        return rawPart
    }

    static func humanizeUniqueComponent(_ uniqueName: String, ownerName: String, category: String) -> String? {
        guard let tail = uniqueName.split(separator: "/").last.map(String.init), !tail.isEmpty else {
            return nil
        }
        if tail.hasSuffix("Blueprint") && !tail.contains("Chassis") && !tail.contains("Systems") && !tail.contains("Helmet") && !tail.contains("Neuroptics") {
            return "\(ownerName) Blueprint"
        }
        let knownPartMap: [(String, String)] = [
            ("Chassis", "Chassis"), ("Helmet", "Neuroptics"), ("Neuroptics", "Neuroptics"),
            ("Systems", "Systems"), ("Harness", "Harness"), ("Wings", "Wings"),
            ("Barrel", "Barrel"), ("Receiver", "Receiver"), ("Stock", "Stock"),
            ("Blade", "Blade"), ("Hilt", "Hilt"), ("Handle", "Handle"), ("Link", "Link"),
            ("Grip", "Grip"), ("String", "String"), ("UpperLimb", "Upper Limb"), ("LowerLimb", "Lower Limb"),
            ("Pouch", "Pouch"), ("Stars", "Stars"), ("Carapace", "Carapace"), ("Cerebrum", "Cerebrum")
        ]
        for (token, clean) in knownPartMap where tail.contains(token) {
            return DataStore.canonical("\(ownerName) \(clean)", category)
        }
        // Common crafting resources (e.g. "OrokinCell" -> "Orokin Cell")
        var spaced = ""
        for ch in tail {
            if ch.isUppercase && !spaced.isEmpty { spaced.append(" ") }
            spaced.append(ch)
        }
        return spaced
    }
}

@MainActor
final class FoundryStore: ObservableObject {
    static let shared = FoundryStore()

    @Published private(set) var catalogue: [MasteryEquipment] = []
    @Published private(set) var mastered: Set<String> = []
    @Published private(set) var statusText = "Equipment: loading…"
    @Published private(set) var lastProfileScanCount = 0

    private(set) var equipmentIndex: [IndexEntry] = []
    private let masteredURL: URL
    private let cacheURL: URL

    private static let categoryFeeds: [(file: String, label: String)] = [
        ("Warframes.json", "Warframes"),
        ("Primary.json", "Primary"),
        ("Secondary.json", "Secondary"),
        ("Melee.json", "Melee"),
        ("Archwing.json", "Archwing"),
        ("Arch-Gun.json", "Arch-Gun"),
        ("Arch-Melee.json", "Arch-Melee"),
        ("Sentinels.json", "Sentinels"),
        ("Pets.json", "Pets")
    ]

    init(directory: URL? = nil) {
        let dir = directory ?? DataStore.appSupportDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.masteredURL = dir.appendingPathComponent("mastered_equipment.json")
        self.cacheURL = dir.appendingPathComponent("equipment_catalogue.json")
        loadLocal()
    }

    func start() {
        if catalogue.isEmpty {
            seedFromPrimeSets(DataStore.shared.sets)
        }
        Task { await refreshCatalogueIfNeeded() }
    }

    /// Ensures Prime sets from `filtered_items.eqmt` are always present with exact part counts,
    /// even completely offline before WFCD category files are downloaded.
    func seedFromPrimeSets(_ sets: [PrimeSet]) {
        var byName = Dictionary(uniqueKeysWithValues: catalogue.map { ($0.name, $0) })
        for s in sets {
            let comps = s.parts.map { CraftingComponent(name: $0.name, count: $0.requiredCount) }
            if let existing = byName[s.id] {
                byName[s.id] = MasteryEquipment(name: existing.name,
                                                category: existing.category,
                                                masteryReq: existing.masteryReq,
                                                maxRank: existing.maxRank,
                                                buildPrice: existing.buildPrice,
                                                isPrime: true,
                                                components: comps)
            } else {
                byName[s.id] = MasteryEquipment(name: s.id,
                                                category: s.type.isEmpty ? "Prime" : s.type,
                                                masteryReq: 0,
                                                maxRank: 30,
                                                buildPrice: 25_000,
                                                isPrime: true,
                                                components: comps)
            }
        }
        applyCatalogue(Array(byName.values))
    }

    func refreshCatalogueIfNeeded(force: Bool = false) async {
        if !force && catalogue.count > 250 { return }
        var merged: [String: MasteryEquipment] = [:]
        for feed in Self.categoryFeeds {
            let url = URL(string: "https://raw.githubusercontent.com/WFCD/warframe-items/master/data/json/\(feed.file)")!
            var req = URLRequest(url: url)
            req.setValue(DataStore.userAgent, forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 20
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let items = await Task.detached(priority: .utility) {
                MasteryMath.parseCategoryJSON(data, categoryLabel: feed.label)
            }.value
            for item in items where merged[item.name] == nil {
                merged[item.name] = item
            }
        }
        guard !merged.isEmpty else { return }
        applyCatalogue(Array(merged.values))
        seedFromPrimeSets(DataStore.shared.sets)
        if let enc = try? JSONEncoder().encode(catalogue) {
            try? enc.write(to: cacheURL, options: .atomic)
        }
    }

    private func applyCatalogue(_ list: [MasteryEquipment]) {
        catalogue = list.sorted { $0.name < $1.name }
        equipmentIndex = catalogue.map { IndexEntry(norm: Matcher.norm($0.name), name: $0.name) }
        statusText = "Equipment: \(catalogue.count) masterable items"
    }

    // MARK: Mastery State & Profile OCR

    func isMastered(_ name: String) -> Bool {
        mastered.contains(name)
    }

    func toggleMastered(_ name: String) {
        if mastered.contains(name) { mastered.remove(name) }
        else { mastered.insert(name) }
        saveMastered()
    }

    func setMastered(_ flag: Bool, for name: String) {
        if flag { mastered.insert(name) } else { mastered.remove(name) }
        saveMastered()
    }

    /// Records mastered items detected on a Profile → Equipment screenshot.
    /// If `markAllVisibleAsMastered` is false (default), only tiles with a `MASTERED` / `MAX`
    /// badge are marked mastered.
    @discardableResult
    func applyProfileScan(_ scanned: [ScannedGridItem], markAllVisibleAsMastered: Bool = false) -> Int {
        var newlyMarked = 0
        for item in scanned where item.isMastered || markAllVisibleAsMastered {
            if !mastered.contains(item.name) {
                mastered.insert(item.name)
                newlyMarked += 1
            }
        }
        lastProfileScanCount = newlyMarked
        if newlyMarked > 0 { saveMastered() }
        return newlyMarked
    }

    func progress() -> MasteryRankProgress {
        var earned = 0
        var total = 0
        var count = 0
        for eq in catalogue {
            total += eq.masteryXP
            if mastered.contains(eq.name) {
                earned += eq.masteryXP
                count += 1
            }
        }
        let r = MasteryMath.rank(forXP: earned)
        return MasteryRankProgress(rank: r.rank,
                                   rankLabel: r.label,
                                   earnedXP: earned,
                                   totalAvailableXP: total,
                                   xpIntoCurrentRank: r.intoRank,
                                   xpNeededForNextRank: r.spanForNext,
                                   masteredCount: count,
                                   totalCount: catalogue.count)
    }

    /// Crafting tree summary for an equipment item: which components are already owned in InventoryStore.
    func componentStatus(for eq: MasteryEquipment, inventory: InventoryStore) -> [(component: CraftingComponent, owned: Int)] {
        eq.components.map { c in
            (c, inventory.ownedCount(for: c.name))
        }
    }

    func isReadyToCraft(_ eq: MasteryEquipment, inventory: InventoryStore) -> Bool {
        guard !eq.components.isEmpty else { return false }
        return eq.components.allSatisfy { c in
            // Only enforce Prime parts / blueprints tracked by inventory (ignore generic resources like Orokin Cell).
            if !c.name.contains("Prime") && !c.name.contains("Blueprint") { return true }
            return inventory.ownedCount(for: c.name) >= c.count
        }
    }

    // MARK: Persistence

    private func loadLocal() {
        if let d = try? Data(contentsOf: masteredURL),
           let dec = try? JSONDecoder().decode(Set<String>.self, from: d) {
            mastered = dec
        }
        if let d = try? Data(contentsOf: cacheURL),
           let dec = try? JSONDecoder().decode([MasteryEquipment].self, from: d), !dec.isEmpty {
            applyCatalogue(dec)
        }
    }

    private func saveMastered() {
        if let d = try? JSONEncoder().encode(mastered) {
            try? d.write(to: masteredURL, options: .atomic)
        }
    }
}
