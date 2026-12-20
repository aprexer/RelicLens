// Scanned Prime inventory, picked fissure reward history, CSV import/export,
// and the Prime Set Manager (complete sets, missing parts, set-vs-parts value).

import Foundation

struct FissurePickRecord: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    let timestamp: Date
    let itemName: String
    let platAtPick: Double?
    let ducats: Int?
    var addedToInventory: Bool
    let sourceNote: String      // e.g. "Matched IGN" or "Solo reward" or "Manual"
}

struct InventoryPageSnapshot: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    let capturedAt: Date
    let items: [String: Int]    // itemName -> count on that page
}

struct MissingSetPart: Identifiable, Equatable, Sendable {
    var id: String { part.name }
    let part: PrimeSetPart
    let missingCount: Int
}

struct SetProgress: Identifiable, Equatable, Sendable {
    var id: String { primeSet.id }
    let primeSet: PrimeSet
    let completeSetsCount: Int
    let distinctOwnedParts: Int
    let totalRequiredUnits: Int
    let ownedUnitsTowardNext: Int
    let missingParts: [MissingSetPart]
    let setPlat: Double?
    let partsPlatSum: Double
    let partsDucatsSum: Int

    var completionFraction: Double {
        guard totalRequiredUnits > 0 else { return 0 }
        if completeSetsCount > 0 { return 1.0 }
        return Double(ownedUnitsTowardNext) / Double(totalRequiredUnits)
    }

    /// Positive means selling as a complete set earns more plat than selling individual parts.
    var setPremiumPlat: Double? {
        guard let sp = setPlat, sp > 0 else { return nil }
        return sp - partsPlatSum
    }

    var sellAdvice: String {
        guard let diff = setPremiumPlat else { return "Check live set orders" }
        if diff >= 3 {
            return "Sell as Set (+\(Int(diff.rounded())) plat)"
        } else if diff <= -3 {
            return "Sell Parts (+\(Int((-diff).rounded())) plat)"
        }
        return "Set ≈ Parts"
    }
}

struct InventoryTotals: Equatable, Sendable {
    let distinctItems: Int
    let totalUnits: Int
    let totalPlat: Double
    let totalDucats: Int
    let completeSetsCount: Int
}

/// Rich reward-card metadata (T-025): full set plat, owned/needed per part, mastered and vaulted flags.
struct RewardCardMeta: Equatable, Sendable {
    let setName: String?
    let fullSetPlat: Double?
    let ownedCount: Int
    let requiredCount: Int?
    let setOwnedUnits: Int
    let setTotalUnits: Int
    let isMastered: Bool
    let isVaulted: Bool

    /// Compact `owned/needed` pill (e.g. `1/1`, `0/2`) or `OWNED ×N` for standalone items like Forma.
    var ownedNeededText: String? {
        if let req = requiredCount {
            return "\(ownedCount)/\(req)"
        }
        return ownedCount > 0 ? "×\(ownedCount)" : nil
    }

    var needsForUnmasteredSet: Bool {
        guard let req = requiredCount else { return false }
        return !isMastered && ownedCount < req
    }
}

/// Filters for the Inventory tab (T-027).
struct InventoryFilter: Equatable, Sendable {
    var query: String = ""
    var minPlat: Double = 0
    var moreThanOne: Bool = false
    var vaultedOnly: Bool = false
    var setCompleteOnly: Bool = false
    var listingPlacedOnly: Bool = false
    var masteredOnly: Bool = false
}

struct InventoryDisplayRow: Identifiable, Equatable, Sendable {
    var id: String { name }
    let name: String
    let count: Int
    let avgPlat: Double
    let ducats: Int
    let vaulted: Bool
    let setComplete: Bool
    let hasActiveListing: Bool
    let isMastered: Bool

    var totalPlat: Double { avgPlat * Double(count) }
    var totalDucats: Int { ducats * count }
}

@MainActor
final class InventoryStore: ObservableObject {
    static let shared = InventoryStore()

    @Published private(set) var counts: [String: Int] = [:]
    @Published private(set) var recentPicks: [FissurePickRecord] = []
    @Published private(set) var lastPageItems: [ScannedGridItem] = []
    @Published private(set) var pagesScannedInSession = 0

    private let inventoryURL: URL
    private let picksURL: URL

    init(directory: URL? = nil) {
        let dir = directory ?? DataStore.appSupportDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.inventoryURL = dir.appendingPathComponent("inventory.json")
        self.picksURL = dir.appendingPathComponent("fissure_picks.json")
        load()
    }

    func ownedCount(for itemName: String) -> Int {
        counts[itemName] ?? 0
    }

    func setCount(_ count: Int, for itemName: String) {
        if count <= 0 {
            counts.removeValue(forKey: itemName)
        } else {
            counts[itemName] = count
        }
        saveInventory()
    }

    func adjustCount(by delta: Int, for itemName: String) {
        setCount(max(0, ownedCount(for: itemName) + delta), for: itemName)
    }

    func clearAll() {
        counts.removeAll()
        lastPageItems = []
        pagesScannedInSession = 0
        saveInventory()
    }

    /// Applies one scanned page from the in-game Inventory screen.
    /// - `replaceExisting == true`: starts a fresh inventory scan from this page.
    /// - `replaceExisting == false`: merges this page into the current inventory, overwriting
    ///   each seen item's stack count with the tile's `×N` badge (so rescanning the same tile
    ///   updates its stack count instead of doubling it!).
    func applyScannedPage(_ scanned: [ScannedGridItem], replaceExisting: Bool = false) {
        if replaceExisting {
            counts.removeAll()
            pagesScannedInSession = 0
        }
        guard !scanned.isEmpty else { return }
        lastPageItems = scanned
        pagesScannedInSession += 1
        // Sum only when two distinct tiles on the SAME screenshot share a name (rare, e.g. built + BP mapped same);
        // across separate page scans, overwrite by item name so overlapping scroll rows don't double-count.
        var pageTotals: [String: Int] = [:]
        for item in scanned {
            pageTotals[item.name, default: 0] += max(1, item.count)
        }
        for (name, pageCount) in pageTotals {
            counts[name] = pageCount
        }
        saveInventory()
    }

    // MARK: Fissure Reward Picks (T-009)

    func recordFissurePick(item: RewardItem, autoAdd: Bool, sourceNote: String) {
        let rec = FissurePickRecord(timestamp: Date(),
                                    itemName: item.name,
                                    platAtPick: item.plat,
                                    ducats: item.ducats,
                                    addedToInventory: autoAdd,
                                    sourceNote: sourceNote)
        recentPicks.insert(rec, at: 0)
        if recentPicks.count > 100 { recentPicks = Array(recentPicks.prefix(100)) }
        if autoAdd {
            adjustCount(by: 1, for: item.name)
        }
        savePicks()
    }

    func commitPickToInventory(id: UUID) {
        guard let idx = recentPicks.firstIndex(where: { $0.id == id }),
              !recentPicks[idx].addedToInventory else { return }
        recentPicks[idx].addedToInventory = true
        adjustCount(by: 1, for: recentPicks[idx].itemName)
        savePicks()
    }

    // MARK: Set Manager & Totals (T-010)

    func totals(using store: DataStore) -> InventoryTotals {
        var units = 0
        var plat = 0.0
        var ducats = 0
        for (name, c) in counts where c > 0 {
            units += c
            let p = store.priceMap[name]?.plat ?? store.items[name]?.plat ?? 0
            plat += p * Double(c)
            ducats += (store.items[name]?.ducats ?? 0) * c
        }
        let setsComplete = allSetProgress(using: store).reduce(0) { $0 + $1.completeSetsCount }
        return InventoryTotals(distinctItems: counts.count,
                               totalUnits: units,
                               totalPlat: plat,
                               totalDucats: ducats,
                               completeSetsCount: setsComplete)
    }

    func allSetProgress(using store: DataStore) -> [SetProgress] {
        store.sets.map { computeProgress(for: $0, using: store) }
    }

    func computeProgress(for primeSet: PrimeSet, using store: DataStore) -> SetProgress {
        var complete = Int.max
        var distinctOwned = 0
        var totalReq = 0
        var ownedTowardNext = 0
        var missing: [MissingSetPart] = []
        var partsPlat = 0.0
        var partsDucats = 0

        for part in primeSet.parts {
            let req = max(1, part.requiredCount)
            let have = ownedCount(for: part.name)
            complete = min(complete, have / req)
            if have > 0 { distinctOwned += 1 }
            totalReq += req

            let unitPlat = store.priceMap[part.name]?.plat ?? store.items[part.name]?.plat ?? 0
            partsPlat += unitPlat * Double(req)
            partsDucats += (part.ducats ?? store.items[part.name]?.ducats ?? 0) * req
        }
        if primeSet.parts.isEmpty { complete = 0 }

        // Remainder toward the next incomplete set (after setting aside any full sets).
        for part in primeSet.parts {
            let req = max(1, part.requiredCount)
            let remainder = max(0, ownedCount(for: part.name) - complete * req)
            let used = min(req, remainder)
            ownedTowardNext += used
            if used < req {
                missing.append(MissingSetPart(part: part, missingCount: req - used))
            }
        }

        let setPlat = store.priceMap[primeSet.setMarketName]?.plat
        return SetProgress(primeSet: primeSet,
                           completeSetsCount: complete,
                           distinctOwnedParts: distinctOwned,
                           totalRequiredUnits: totalReq,
                           ownedUnitsTowardNext: ownedTowardNext,
                           missingParts: missing,
                           setPlat: setPlat,
                           partsPlatSum: partsPlat,
                           partsDucatsSum: partsDucats)
    }

    /// Short set-progress tag for fissure reward cards (e.g. "SET 3/4" when this drop finishes or advances a set).
    func setHint(for itemName: String, using store: DataStore) -> String? {
        guard let set = store.sets.first(where: { $0.parts.contains(where: { $0.name == itemName }) }) else {
            return nil
        }
        let prog = computeProgress(for: set, using: store)
        if prog.completeSetsCount > 0 {
            return "\(prog.completeSetsCount)× SET READY"
        }
        if prog.ownedUnitsTowardNext > 0, prog.missingParts.contains(where: { $0.part.name == itemName }) {
            return "NEED (\(prog.ownedUnitsTowardNext)/\(prog.totalRequiredUnits) SET)"
        }
        return nil
    }

    /// Full reward-card context (T-025): full set plat price, owned/needed per part (`1/1`),
    /// mastered state (from `FoundryStore`), and vaulted flag.
    func rewardCardMeta(for itemName: String, using store: DataStore, isMastered: (String) -> Bool) -> RewardCardMeta {
        let owned = ownedCount(for: itemName)
        let itemVaulted = store.items[itemName]?.vaulted ?? false
        if let set = store.sets.first(where: { $0.parts.contains(where: { $0.name == itemName }) }),
           let part = set.parts.first(where: { $0.name == itemName }) {
            let prog = computeProgress(for: set, using: store)
            return RewardCardMeta(setName: set.id,
                                  fullSetPlat: prog.setPlat,
                                  ownedCount: owned,
                                  requiredCount: max(1, part.requiredCount),
                                  setOwnedUnits: prog.completeSetsCount > 0 ? prog.totalRequiredUnits : prog.ownedUnitsTowardNext,
                                  setTotalUnits: prog.totalRequiredUnits,
                                  isMastered: isMastered(set.id),
                                  isVaulted: itemVaulted || set.vaulted)
        }
        return RewardCardMeta(setName: nil,
                              fullSetPlat: nil,
                              ownedCount: owned,
                              requiredCount: nil,
                              setOwnedUnits: 0,
                              setTotalUnits: 0,
                              isMastered: false,
                              isVaulted: itemVaulted)
    }

    /// Filters owned inventory rows for the Inventory tab (T-027).
    func filteredRows(filter: InventoryFilter,
                      using store: DataStore,
                      isMastered: (String) -> Bool,
                      activeListingNames: Set<String>) -> [InventoryDisplayRow] {
        let q = filter.query.trimmingCharacters(in: .whitespaces).lowercased()
        let lowerListings = Set(activeListingNames.map { $0.lowercased() })

        // Precompute set membership & completion once so filtering is O(N).
        var setForPart: [String: PrimeSet] = [:]
        var completeSetIDs = Set<String>()
        for s in store.sets {
            let prog = computeProgress(for: s, using: store)
            if prog.completeSetsCount > 0 { completeSetIDs.insert(s.id) }
            for p in s.parts { setForPart[p.name] = s }
        }

        return counts.compactMap { name, count -> InventoryDisplayRow? in
            guard count > 0 else { return nil }
            if !q.isEmpty && !name.lowercased().contains(q) { return nil }

            let avgPlat = store.priceMap[name]?.plat ?? store.items[name]?.plat ?? 0
            let ducats = store.items[name]?.ducats ?? 0
            let owningSet = setForPart[name]
            let vaulted = store.items[name]?.vaulted ?? owningSet?.vaulted ?? false
            let setComplete = owningSet.map { completeSetIDs.contains($0.id) } ?? false
            let listed = lowerListings.contains(name.lowercased())
                || (owningSet.map { lowerListings.contains($0.setMarketName.lowercased()) } ?? false)
            let mastered = owningSet.map { isMastered($0.id) } ?? isMastered(name)

            if filter.minPlat > 0 && avgPlat < filter.minPlat { return nil }
            if filter.moreThanOne && count <= 1 { return nil }
            if filter.vaultedOnly && !vaulted { return nil }
            if filter.setCompleteOnly && !setComplete { return nil }
            if filter.listingPlacedOnly && !listed { return nil }
            if filter.masteredOnly && !mastered { return nil }

            return InventoryDisplayRow(name: name,
                                       count: count,
                                       avgPlat: avgPlat,
                                       ducats: ducats,
                                       vaulted: vaulted,
                                       setComplete: setComplete,
                                       hasActiveListing: listed,
                                       isMastered: mastered)
        }
        .sorted {
            if abs($0.totalPlat - $1.totalPlat) > 0.01 { return $0.totalPlat > $1.totalPlat }
            return $0.name < $1.name
        }
    }

    static func filteredTotals(_ rows: [InventoryDisplayRow]) -> (items: Int, units: Int, plat: Double, ducats: Int) {
        let units = rows.reduce(0) { $0 + $1.count }
        let plat = rows.reduce(0.0) { $0 + $1.totalPlat }
        let ducats = rows.reduce(0) { $0 + $1.totalDucats }
        return (rows.count, units, plat, ducats)
    }

    // MARK: CSV Import / Export

    func exportCSV(using store: DataStore) -> String {
        var lines = ["Item,Count,PlatEach,PlatTotal,DucatsEach,Vaulted"]
        for name in counts.keys.sorted() {
            guard let c = counts[name], c > 0 else { continue }
            let p = store.priceMap[name]?.plat ?? store.items[name]?.plat ?? 0
            let d = store.items[name]?.ducats ?? 0
            let v = store.items[name]?.vaulted ?? false
            let escaped = name.contains(",") ? "\"\(name)\"" : name
            lines.append(String(format: "%@,%d,%.1f,%.1f,%d,%@", escaped, c, p, p * Double(c), d, v ? "true" : "false"))
        }
        return lines.joined(separator: "\n")
    }

    func importCSV(_ csv: String, replaceExisting: Bool = false) -> Int {
        if replaceExisting { counts.removeAll() }
        var imported = 0
        for rawLine in csv.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.lowercased().hasPrefix("item,") { continue }
            let cols = line.split(separator: ",", omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: CharacterSet(charactersIn: " \""))
            }
            guard cols.count >= 2, !cols[0].isEmpty, let c = Int(cols[1]), c >= 0 else { continue }
            if c == 0 {
                counts.removeValue(forKey: cols[0])
            } else {
                counts[cols[0]] = c
                imported += 1
            }
        }
        saveInventory()
        return imported
    }

    // MARK: Persistence

    private func load() {
        if let d = try? Data(contentsOf: inventoryURL),
           let decoded = try? JSONDecoder().decode([String: Int].self, from: d) {
            counts = decoded
        }
        if let pd = try? Data(contentsOf: picksURL),
           let decodedPicks = try? JSONDecoder().decode([FissurePickRecord].self, from: pd) {
            recentPicks = decodedPicks
        }
    }

    private func saveInventory() {
        guard let d = try? JSONEncoder().encode(counts) else { return }
        try? d.write(to: inventoryURL, options: .atomic)
    }

    private func savePicks() {
        guard let d = try? JSONEncoder().encode(recentPicks) else { return }
        try? d.write(to: picksURL, options: .atomic)
    }
}

/// Live Sync runs a full text read about once a second, so it turns itself off when it's left
/// on with nothing new to read (fair-play rule 5: light on the game).
enum LiveSyncPolicy {
    static let idleLimit: TimeInterval = 5 * 60

    static func shouldStop(lastActivity: Date, now: Date) -> Bool {
        now.timeIntervalSince(lastActivity) >= idleLimit
    }
}
