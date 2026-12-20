// AlecaFrame-style Missing Primes tracker, Mastery Rank-Up Ease Advisor ("what's easiest next
// and how to get it"), weapon-to-weapon crafting trees, and Profile OCR Mastery state.
// Uses WFCD's public warframe-items feeds and drop tables (never private DE profile APIs).

import Foundation

struct CraftingComponent: Codable, Hashable, Sendable, Identifiable {
    var id: String { "\(name)-\(rawUniqueName ?? "")" }
    var name: String
    let count: Int
    var rawUniqueName: String?
    var buildTimeSeconds: Int?
    var buildPrice: Int?

    init(name: String, count: Int, rawUniqueName: String? = nil,
         buildTimeSeconds: Int? = nil, buildPrice: Int? = nil) {
        self.name = name
        self.count = count
        self.rawUniqueName = rawUniqueName
        self.buildTimeSeconds = buildTimeSeconds
        self.buildPrice = buildPrice
    }
}

/// Filters for Foundry & Mastery lists (T-028).
struct FoundryFilter: Equatable, Sendable {
    var readyToBuildOnly = false
    var enoughMasteryOnly = false
    var usedForCraftingOnly = false
    var favoritesOnly = false
    var vaultedOnly = false
}

/// Crafting tree summary totals for a Warframe, weapon, or companion (T-028).
struct FoundryCraftingTotals: Equatable, Sendable {
    let blueprintsNeeded: Int
    let resourcesNeeded: Int
    let totalCredits: Int
    let minBuildTimeSeconds: Int   // parallel component builds + main build
    let maxBuildTimeSeconds: Int   // sequential component builds + main build

    static func formatDuration(_ seconds: Int) -> String {
        guard seconds > 0 else { return "Instant" }
        let totalHours = Int((Double(seconds) / 3600.0).rounded())
        if totalHours < 1 {
            let mins = max(1, seconds / 60)
            return "\(mins)m"
        }
        if totalHours < 24 { return "\(totalHours)h" }
        let days = totalHours / 24
        let remHours = totalHours % 24
        return remHours == 0 ? "\(days)d" : "\(days)d \(remHours)h"
    }
}

struct MasteryEquipment: Codable, Hashable, Sendable, Identifiable {
    var id: String { name }
    let uniqueName: String
    let name: String
    let category: String        // "Warframes", "Primary", "Secondary", "Melee", "Archwing", "Sentinels", "Pets"
    let masteryReq: Int
    let maxRank: Int            // 30 (or 40 for Kuva/Tenet/Coda/Paracesis/Necramech)
    let buildPrice: Int?        // Foundry credits
    let bpCost: Int?            // Orbiter Market blueprint credits (nil if not sold for credits in Market)
    let buildTimeSeconds: Int?
    let isPrime: Bool
    let vaulted: Bool
    let clanLab: String?        // e.g. "Tenno Lab", "Energy Lab", "Chem Lab", "Bio Lab"
    let wikiURL: String?
    var components: [CraftingComponent]
    var usedToCraft: [String]   // other weapons that consume this item as a Foundry ingredient!

    init(uniqueName: String = "", name: String, category: String, masteryReq: Int, maxRank: Int = 30,
         buildPrice: Int? = nil, bpCost: Int? = nil, buildTimeSeconds: Int? = nil,
         isPrime: Bool, vaulted: Bool = false, clanLab: String? = nil, wikiURL: String? = nil,
         components: [CraftingComponent] = [], usedToCraft: [String] = []) {
        self.uniqueName = uniqueName
        self.name = name
        self.category = category
        self.masteryReq = masteryReq
        self.maxRank = maxRank
        self.buildPrice = buildPrice
        self.bpCost = bpCost
        self.buildTimeSeconds = buildTimeSeconds
        self.isPrime = isPrime
        self.vaulted = vaulted
        self.clanLab = clanLab
        self.wikiURL = wikiURL
        self.components = components
        self.usedToCraft = usedToCraft
    }

    var xpPerRank: Int {
        switch category {
        case "Warframes", "Archwing", "Sentinels", "Pets", "Companions", "K-Drives", "Railjack":
            return 200
        default:
            return 100
        }
    }

    var masteryXP: Int { xpPerRank * maxRank }
}

struct MasteryRankProgress: Equatable, Sendable {
    let rank: Int               // 0..30, or 31+ for Legendary 1+
    let rankLabel: String       // e.g. "MR 18" or "Legendary 4"
    let nextRankLabel: String   // e.g. "MR 19"
    let earnedXP: Int
    let equipmentXP: Int
    let bonusXP: Int            // Star Chart + Steel Path + Railjack/Drifter Intrinsics XP
    let totalAvailableXP: Int
    let xpIntoCurrentRank: Int
    let xpNeededForNextRank: Int
    let xpRemainingToNextRank: Int
    let masteredCount: Int
    let totalCount: Int
    let primesMastered: Int
    let primesTotal: Int
}

// MARK: - Missing Primes Checklist Models

struct OwnedRelicMatch: Hashable, Sendable, Identifiable {
    var id: String { relicID }
    let relicID: String
    let ownedCount: Int
    let rarity: Rarity
    let vaulted: Bool
}

struct PrimePartStatus: Hashable, Sendable, Identifiable {
    var id: String { part.name }
    let part: PrimeSetPart
    let shortLabel: String      // e.g. "BP", "Systems", "Barrel ×2"
    let ownedCount: Int
    let missingCount: Int
    let unitPlat: Double?
    let missingPlatCost: Double
    let ownedRelics: [OwnedRelicMatch]
    let unvaultedRelics: [String]
}

struct PrimeProgressRow: Identifiable, Equatable, Sendable {
    var id: String { primeSet.id }
    let primeSet: PrimeSet
    let masteryXP: Int
    let masteryReq: Int
    let isMastered: Bool
    let partialRank: Int?
    let ownedUnits: Int
    let requiredUnits: Int
    let isReadyToCraft: Bool
    let platToFinish: Double
    let fullSetPlat: Double?
    let ownedRelicsForMissingCount: Int
    let hasUnvaultedRelicsForMissing: Bool
    let parts: [PrimePartStatus]
}

// MARK: - Easiest Mastery Advisor ("What to rank next & HOW to get it")

enum AcquisitionKind: String, Sendable, Equatable {
    case readyToCraft = "Ready to Craft"
    case instantCredits = "Market (Instant Credits)"
    case marketBlueprint = "Market Blueprint (Credits)"
    case clanDojo = "Clan Dojo Lab"
    case cheapOrClosePrime = "Easy Prime"
    case bossOrMission = "Boss / Mission Farm"
    case farmablePrime = "Unvaulted Prime"
    case vaultedPrime = "Vaulted Prime"
    case specialOrAdversary = "Special / Adversary"
}

struct MasteryRecommendation: Identifiable, Equatable, Sendable {
    var id: String { equipment.name }
    let equipment: MasteryEquipment
    let kind: AcquisitionKind
    let easeScore: Double       // 0–100 (higher = faster & easier Mastery XP right now)
    let remainingXP: Int        // accounts for partial rank if already partially leveled
    let currentRank: Int
    let badgeText: String       // short pill, e.g. "25,000 Cr Instant" or "12p to finish" or "Tenno Lab"
    let howToSteps: [String]    // plain-English step-by-step instructions
    let platToFinish: Double?
    let mrLocked: Bool          // true if item's masteryReq > player's current MR
    let keepForCrafting: [String] // unmastered weapons that require this weapon as an ingredient!
}

// MARK: - Mastery Maths & WFCD Item Parser

enum MasteryMath {
    /// Weapons sold pre-built for Credits directly in the Orbiter Market console (zero 12h craft wait!).
    static let instantCreditMarketItems: [String: Int] = [
        "MK1-Braton": 15_000, "MK1-Paris": 15_000, "MK1-Strun": 15_000,
        "MK1-Kunai": 15_000, "MK1-Furis": 15_000,
        "MK1-Bo": 15_000, "MK1-Furax": 15_000,
        "Braton": 25_000, "Strun": 25_000,
        "Lato": 10_000, "Aklato": 25_000, "Lex": 50_000, "Sicarus": 20_000
    ]

    /// Cumulative Mastery XP needed to reach `rank` (MR 1..30 = 2500 * r^2; LR 1+ = +147,500 each).
    static func xpRequired(forRank rank: Int) -> Int {
        if rank <= 0 { return 0 }
        if rank <= 30 { return 2_500 * rank * rank }
        return 2_250_000 + (rank - 30) * 147_500
    }

    static func rank(forXP xp: Int) -> (rank: Int, label: String, nextLabel: String, intoRank: Int, spanForNext: Int) {
        let safeXP = max(0, xp)
        var r = 0
        while xpRequired(forRank: r + 1) <= safeXP && r < 60 {
            r += 1
        }
        let floorXP = xpRequired(forRank: r)
        let nextXP = xpRequired(forRank: r + 1)
        let label = r > 30 ? "Legendary \(r - 30)" : "MR \(r)"
        let nextR = r + 1
        let nextLabel = nextR > 30 ? "Legendary \(nextR - 30)" : "MR \(nextR)"
        return (r, label, nextLabel, safeXP - floorXP, nextXP - floorXP)
    }

    /// Items mistakenly tagged `masterable: false` in WFCD's category JSONs even though Warframe
    /// awards Mastery XP for them and shows them in Show Profile → Equipment.
    private static let forceMasterableNames: Set<String> = [
        "Venari", "Venari Prime"
    ]

    /// Parses one WFCD `warframe-items` category JSON file into masterable equipment entries.
    static func parseCategoryJSON(_ data: Data, categoryLabel: String) -> [MasteryEquipment] {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }
        var out: [MasteryEquipment] = []
        for item in arr {
            guard let name = item["name"] as? String, !name.isEmpty else { continue }
            if let masterable = item["masterable"] as? Bool, !masterable, !forceMasterableNames.contains(name) { continue }
            if name.hasPrefix("<") { continue }

            let uName = (item["uniqueName"] as? String) ?? ""
            let mr = (item["masteryReq"] as? Int) ?? ((item["masteryReq"] as? NSNumber)?.intValue ?? 0)
            let buildPrice = (item["buildPrice"] as? Int) ?? (item["buildPrice"] as? NSNumber)?.intValue
            let bpCost = (item["bpCost"] as? Int) ?? (item["bpCost"] as? NSNumber)?.intValue
            let buildTime = (item["buildTime"] as? Int) ?? (item["buildTime"] as? NSNumber)?.intValue
            let vaulted = (item["vaulted"] as? Bool) ?? false
            let wiki = (item["wikiaUrl"] as? String)
                ?? "https://wiki.warframe.com/w/\(name.replacingOccurrences(of: " ", with: "_"))"
            let maxLvl = (item["maxLevelCap"] as? Int)
                ?? (isRank40Equipment(name) ? 40 : 30)

            var comps: [CraftingComponent] = []
            var detectedLab: String?
            if let rawComps = item["components"] as? [[String: Any]] {
                for c in rawComps {
                    let count = max(1, (c["itemCount"] as? Int) ?? ((c["itemCount"] as? NSNumber)?.intValue ?? 1))
                    let compUnique = c["uniqueName"] as? String
                    let compBuildTime = (c["buildTime"] as? Int) ?? (c["buildTime"] as? NSNumber)?.intValue
                    let compBuildPrice = (c["buildPrice"] as? Int) ?? (c["buildPrice"] as? NSNumber)?.intValue
                    if let cu = compUnique, detectedLab == nil {
                        detectedLab = detectClanLab(uniquePath: cu)
                    }
                    if let cName = c["name"] as? String, !cName.isEmpty {
                        let resolved = resolveComponentName(itemName: name, category: categoryLabel, rawPart: cName)
                        comps.append(CraftingComponent(name: resolved, count: count, rawUniqueName: compUnique,
                                                       buildTimeSeconds: compBuildTime, buildPrice: compBuildPrice))
                    } else if let cu = compUnique,
                              let parsed = humanizeUniqueComponent(cu, ownerName: name, category: categoryLabel) {
                        comps.append(CraftingComponent(name: parsed, count: count, rawUniqueName: cu,
                                                       buildTimeSeconds: compBuildTime, buildPrice: compBuildPrice))
                    }
                }
            }
            if detectedLab == nil {
                detectedLab = detectClanLab(uniquePath: uName)
            }

            out.append(MasteryEquipment(uniqueName: uName,
                                        name: name,
                                        category: categoryLabel,
                                        masteryReq: mr,
                                        maxRank: maxLvl,
                                        buildPrice: buildPrice,
                                        bpCost: bpCost,
                                        buildTimeSeconds: buildTime,
                                        isPrime: name.contains("Prime"),
                                        vaulted: vaulted,
                                        clanLab: detectedLab,
                                        wikiURL: wiki,
                                        components: comps))
        }
        return out
    }

    /// Resolves weapon-as-ingredient references (e.g. Lesion requiring Tipedo, Akbolto requiring 2x Bolto)
    /// across the whole catalogue and populates `usedToCraft` warnings.
    static func resolveCrossItemDependencies(_ items: [MasteryEquipment]) -> [MasteryEquipment] {
        var nameByUnique: [String: String] = [:]
        for eq in items where !eq.uniqueName.isEmpty {
            nameByUnique[eq.uniqueName] = eq.name
        }
        var result = items
        var usedBy: [String: Set<String>] = [:]

        for i in result.indices {
            var mergedComps: [CraftingComponent] = []
            for var c in result[i].components {
                if let ru = c.rawUniqueName, let weaponIngredient = nameByUnique[ru], weaponIngredient != result[i].name {
                    c.name = weaponIngredient
                    usedBy[weaponIngredient, default: []].insert(result[i].name)
                }
                if let existingIdx = mergedComps.firstIndex(where: { $0.name == c.name }) {
                    let prev = mergedComps[existingIdx]
                    mergedComps[existingIdx] = CraftingComponent(name: prev.name,
                                                                 count: prev.count + c.count,
                                                                 rawUniqueName: prev.rawUniqueName,
                                                                 buildTimeSeconds: prev.buildTimeSeconds ?? c.buildTimeSeconds,
                                                                 buildPrice: prev.buildPrice ?? c.buildPrice)
                } else {
                    mergedComps.append(c)
                }
            }
            result[i].components = mergedComps
        }

        for i in result.indices {
            if let consumers = usedBy[result[i].name] {
                result[i].usedToCraft = consumers.sorted()
            }
        }
        return result
    }

    static func detectClanLab(uniquePath: String) -> String? {
        guard uniquePath.contains("ClanTech") || uniquePath.contains("Dojo") else { return nil }
        if uniquePath.contains("/Energy/") { return "Energy Lab" }
        if uniquePath.contains("/Chem/") { return "Chem Lab" }
        if uniquePath.contains("/Bio/") { return "Bio Lab" }
        if uniquePath.contains("/BashLab/") || uniquePath.contains("VentKids") { return "Ventkids Bash Lab" }
        return "Tenno Lab"
    }

    /// Known Clan Dojo Warframes & Archwings whose main/part BPs live in the Tenno Lab even when
    /// WFCD's uniqueName sits under `/Powersuits/`.
    static let tennoLabFramesAndArchwings: Set<String> = [
        "Volt", "Banshee", "Zephyr", "Wukong", "Nezha", "Yareli", "Dagath",
        "Amesha", "Itzal", "Elytron"
    ]

    /// Extracts masterable K-Drives, Kitguns (Solaris + Deimos), and Operator Amp Prisms from
    /// WFCD's `Misc.json`, normalizing `Mote Prism` to `Mote Amp` to match Show Profile → Equipment.
    static func parseMiscMasterableJSON(_ data: Data) -> [MasteryEquipment] {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }
        let deimosKitguns: Set<String> = ["Sporelacer", "Vermisplicer"]
        var out: [MasteryEquipment] = []
        var seen = Set<String>()

        for item in arr {
            guard let rawName = item["name"] as? String, !rawName.isEmpty, !rawName.hasPrefix("<") else { continue }
            let type = (item["type"] as? String) ?? ""
            let masterable = (item["masterable"] as? Bool) ?? false

            let resolvedName: String
            let categoryLabel: String

            if type == "K-Drive Component" && masterable {
                resolvedName = rawName
                categoryLabel = "K-Drives"
            } else if (type == "Kitgun Component" && masterable) || deimosKitguns.contains(rawName) {
                resolvedName = rawName
                categoryLabel = "Kitguns"
            } else if type == "Amp" && rawName.hasSuffix(" Prism") {
                resolvedName = rawName == "Mote Prism" ? "Mote Amp" : rawName
                categoryLabel = "Amps"
            } else {
                continue
            }

            guard seen.insert(resolvedName).inserted else { continue }
            let uName = (item["uniqueName"] as? String) ?? ""
            let mr = (item["masteryReq"] as? Int) ?? ((item["masteryReq"] as? NSNumber)?.intValue ?? 0)
            let buildPrice = (item["buildPrice"] as? Int) ?? (item["buildPrice"] as? NSNumber)?.intValue
            let wiki = (item["wikiaUrl"] as? String)
                ?? "https://wiki.warframe.com/w/\(resolvedName.replacingOccurrences(of: " ", with: "_"))"
            out.append(MasteryEquipment(uniqueName: uName,
                                        name: resolvedName,
                                        category: categoryLabel,
                                        masteryReq: mr,
                                        maxRank: 30,
                                        buildPrice: buildPrice,
                                        bpCost: nil,
                                        buildTimeSeconds: nil,
                                        isPrime: false,
                                        vaulted: false,
                                        clanLab: nil,
                                        wikiURL: wiki,
                                        components: []))
        }
        return out
    }

    static func isRank40Equipment(_ name: String) -> Bool {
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
        var spaced = ""
        for ch in tail {
            if ch.isUppercase && !spaced.isEmpty { spaced.append(" ") }
            spaced.append(ch)
        }
        return spaced
    }

    static func shortPartName(_ fullPartName: String, setID: String, requiredCount: Int) -> String {
        var s = fullPartName
        if s.hasPrefix(setID + " ") {
            s = String(s.dropFirst(setID.count + 1))
        }
        if s == "Blueprint" {
            s = "BP"
        } else if s.hasSuffix(" Blueprint") {
            s = String(s.dropLast(" Blueprint".count))
        }
        return requiredCount > 1 ? "\(s) ×\(requiredCount)" : s
    }
}

// MARK: - Foundry, Missing Primes & Mastery Advisor Store

@MainActor
final class FoundryStore: ObservableObject {
    static let shared = FoundryStore()

    @Published private(set) var catalogue: [MasteryEquipment] = []
    @Published private(set) var mastered: Set<String> = []
    @Published private(set) var partialRanks: [String: Int] = [:]
    @Published private(set) var favorites: Set<String> = []
    /// Optional real in-game Total Mastery XP synced from Warframe's Profile summary header or entered by the user
    /// (accounts for Star Chart, Steel Path junctions, Railjack Intrinsics & Drifter Intrinsics).
    @Published var overrideTotalXP: Int? {
        didSet {
            if let v = overrideTotalXP, v > 0 {
                UserDefaults.standard.set(v, forKey: "syncedTotalMasteryXP")
            } else {
                UserDefaults.standard.removeObject(forKey: "syncedTotalMasteryXP")
            }
        }
    }
    /// Extra Mastery XP from non-equipment sources (Star Chart, Steel Path, Railjack & Drifter Intrinsics).
    /// Stored as an offset on top of Equipment XP so newly mastered gear keeps advancing your MR bar.
    @Published var bonusMasteryXP: Int {
        didSet {
            let clamped = max(0, bonusMasteryXP)
            if clamped > 0 {
                UserDefaults.standard.set(clamped, forKey: "bonusMasteryXP")
            } else {
                UserDefaults.standard.removeObject(forKey: "bonusMasteryXP")
            }
        }
    }
    @Published private(set) var statusText = "Equipment: loading…"
    @Published private(set) var lastProfileScanCount = 0
    @Published private(set) var profileCompletedCount: Int?
    @Published private(set) var profileTotalCount: Int?

    private(set) var equipmentIndex: [IndexEntry] = []
    private let masteredURL: URL
    private let partialURL: URL
    private let favoritesURL: URL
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
        ("SentinelWeapons.json", "Sentinel Weapons"),
        ("Pets.json", "Pets")
    ]

    init(directory: URL? = nil) {
        let dir = directory ?? DataStore.appSupportDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.masteredURL = dir.appendingPathComponent("mastered_equipment.json")
        self.partialURL = dir.appendingPathComponent("partial_ranks.json")
        self.favoritesURL = dir.appendingPathComponent("foundry_favorites.json")
        self.cacheURL = dir.appendingPathComponent("equipment_catalogue.json")
        let savedXP = UserDefaults.standard.integer(forKey: "syncedTotalMasteryXP")
        self._overrideTotalXP = Published(initialValue: savedXP > 0 ? savedXP : nil)
        let savedBonus = UserDefaults.standard.integer(forKey: "bonusMasteryXP")
        self._bonusMasteryXP = Published(initialValue: max(0, savedBonus))
        loadLocal()
    }

    func start() {
        if catalogue.isEmpty {
            seedFromPrimeSets(DataStore.shared.sets)
        }
        Task { await refreshCatalogueIfNeeded() }
    }

    /// Ensures Prime sets from `filtered_items.eqmt` are always present with exact part counts and vaulted status.
    func seedFromPrimeSets(_ sets: [PrimeSet]) {
        var byName = Dictionary(uniqueKeysWithValues: catalogue.map { ($0.name, $0) })
        for s in sets {
            let comps = s.parts.map { CraftingComponent(name: $0.name, count: $0.requiredCount) }
            if var existing = byName[s.id] {
                existing = MasteryEquipment(uniqueName: existing.uniqueName,
                                            name: existing.name,
                                            category: existing.category,
                                            masteryReq: existing.masteryReq,
                                            maxRank: existing.maxRank,
                                            buildPrice: existing.buildPrice,
                                            bpCost: nil,
                                            buildTimeSeconds: existing.buildTimeSeconds,
                                            isPrime: true,
                                            vaulted: s.vaulted,
                                            clanLab: nil,
                                            wikiURL: existing.wikiURL,
                                            components: comps,
                                            usedToCraft: existing.usedToCraft)
                byName[s.id] = existing
            } else {
                byName[s.id] = MasteryEquipment(name: s.id,
                                                category: s.type.isEmpty ? "Warframes" : s.type,
                                                masteryReq: 0,
                                                maxRank: 30,
                                                buildPrice: 25_000,
                                                isPrime: true,
                                                vaulted: s.vaulted,
                                                wikiURL: "https://wiki.warframe.com/w/\(s.id.replacingOccurrences(of: " ", with: "_"))",
                                                components: comps)
            }
        }
        applyCatalogue(MasteryMath.resolveCrossItemDependencies(Array(byName.values)))
    }

    func refreshCatalogueIfNeeded(force: Bool = false) async {
        let hasExtended = catalogue.contains { $0.category == "Sentinel Weapons" }
            && catalogue.contains { $0.category == "Amps" }
            && catalogue.contains { $0.category == "K-Drives" }
            && catalogue.contains { $0.category == "Kitguns" }
            && catalogue.contains { $0.name == "Venari" }
            && catalogue.contains { $0.name == "Plexus" }
        if !force && catalogue.count > 250 && hasExtended { return }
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
        // Also fetch K-Drives, Kitguns (Solaris + Deimos), and Operator Amp Prisms from Misc.json.
        if let miscURL = URL(string: "https://raw.githubusercontent.com/WFCD/warframe-items/master/data/json/Misc.json") {
            var req = URLRequest(url: miscURL)
            req.setValue(DataStore.userAgent, forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 25
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200 {
                let miscItems = await Task.detached(priority: .utility) {
                    MasteryMath.parseMiscMasterableJSON(data)
                }.value
                for item in miscItems where merged[item.name] == nil {
                    merged[item.name] = item
                }
            }
        }
        // Railjack Plexus awards 6,000 Mastery XP and appears in Show Profile → Equipment,
        // even though it isn't listed as a masterable weapon in WFCD's category feeds.
        if merged["Plexus"] == nil {
            merged["Plexus"] = MasteryEquipment(name: "Plexus",
                                                category: "Railjack",
                                                masteryReq: 0,
                                                maxRank: 30,
                                                isPrime: false,
                                                wikiURL: "https://wiki.warframe.com/w/Plexus")
        }
        guard !merged.isEmpty else { return }
        let resolved = MasteryMath.resolveCrossItemDependencies(Array(merged.values))
        applyCatalogue(resolved)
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

    // MARK: Mastery State, Bulk Helpers & Profile Sync

    func isMastered(_ name: String) -> Bool {
        mastered.contains(name)
    }

    func isFavorite(_ name: String) -> Bool {
        favorites.contains(name)
    }

    func toggleFavorite(_ name: String) {
        if favorites.contains(name) {
            favorites.remove(name)
        } else {
            favorites.insert(name)
        }
        saveFavorites()
    }

    func toggleMastered(_ name: String) {
        if mastered.contains(name) {
            mastered.remove(name)
        } else {
            mastered.insert(name)
            partialRanks.removeValue(forKey: name)
        }
        saveMastered()
    }

    func setMastered(_ flag: Bool, for name: String) {
        if flag {
            mastered.insert(name)
            partialRanks.removeValue(forKey: name)
        } else {
            mastered.remove(name)
        }
        saveMastered()
    }

    func markBulk(_ names: [String], mastered flag: Bool = true) {
        for n in names {
            if flag {
                mastered.insert(n)
                partialRanks.removeValue(forKey: n)
            } else {
                mastered.remove(n)
            }
        }
        saveMastered()
    }

    func clearAllMastery() {
        mastered.removeAll()
        partialRanks.removeAll()
        overrideTotalXP = nil
        bonusMasteryXP = 0
        profileCompletedCount = nil
        profileTotalCount = nil
        saveMastered()
    }

    /// Syncs RelicLens with your actual in-game Mastery Rank (and optional "Next Rank in X XP"
    /// from Warframe's Profile screen) by storing the Star Chart / Intrinsics XP offset so future
    /// mastered items continue advancing your MR bar automatically.
    func setInGameMastery(rank: Int, xpToNextRank: Int? = nil) {
        let clampedRank = max(0, min(60, rank))
        let floor = MasteryMath.xpRequired(forRank: clampedRank)
        let targetTotal: Int
        if let rem = xpToNextRank, rem > 0 {
            let nextFloor = MasteryMath.xpRequired(forRank: clampedRank + 1)
            targetTotal = max(floor, nextFloor - rem)
        } else {
            targetTotal = floor
        }
        let equipXP = currentEquipmentXP()
        bonusMasteryXP = max(0, targetTotal - equipXP)
        overrideTotalXP = targetTotal > equipXP + bonusMasteryXP ? targetTotal : nil
    }

    func setInGameTotalXP(_ totalXP: Int) {
        let safe = max(0, totalXP)
        let equipXP = currentEquipmentXP()
        bonusMasteryXP = max(0, safe - equipXP)
        overrideTotalXP = nil
    }

    private func currentEquipmentXP() -> Int {
        var equipXP = 0
        for eq in catalogue {
            if mastered.contains(eq.name) {
                equipXP += eq.masteryXP
            } else if let r = partialRanks[eq.name], r > 0 {
                equipXP += min(eq.maxRank, r) * eq.xpPerRank
            }
        }
        return equipXP
    }

    func applyProfileHeader(_ header: ProfileHeaderReading) {
        if let c = header.completedCount, c > 0 {
            profileCompletedCount = c
        }
        if let t = header.profileTotalCount, t > 0 {
            profileTotalCount = t
        }
        if let total = header.totalMasteryXP, total > 0 {
            setInGameTotalXP(total)
        } else if let mr = header.masteryRank, mr > 0 {
            setInGameMastery(rank: mr, xpToNextRank: header.xpToNextRank)
        }
    }

    /// Records mastered and partially ranked items from a Profile → Equipment screenshot.
    @discardableResult
    func applyProfileScan(_ scanned: [ScannedGridItem], markAllVisibleAsMastered: Bool = false) -> Int {
        let eqByName = Dictionary(uniqueKeysWithValues: catalogue.map { ($0.name, $0) })
        var newlyMarked = 0
        var partialChanged = false

        for item in scanned {
            let maxLvl = eqByName[item.name]?.maxRank ?? 30
            if markAllVisibleAsMastered || item.isMastered || (item.detectedRank ?? 0) >= maxLvl {
                if !mastered.contains(item.name) {
                    mastered.insert(item.name)
                    partialRanks.removeValue(forKey: item.name)
                    newlyMarked += 1
                }
            } else if let r = item.detectedRank, r > 0 && r < maxLvl && !mastered.contains(item.name) {
                if (partialRanks[item.name] ?? 0) != r {
                    partialRanks[item.name] = r
                    partialChanged = true
                }
            }
        }
        lastProfileScanCount = newlyMarked
        if newlyMarked > 0 || partialChanged { saveMastered() }
        return newlyMarked
    }

    /// Imports mastered items from a newline/CSV list or WFInfo `equipment.json`.
    func importMasteredList(_ text: String) -> Int {
        let knownNames = Dictionary(uniqueKeysWithValues: catalogue.map { ($0.name.lowercased(), $0.name) })
        var count = 0

        // Try WFInfo equipment.json format first (`{"Ash Prime": {"mastered": true, ...}}`).
        if let data = text.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            for (k, v) in obj {
                if let dict = v as? [String: Any], (dict["mastered"] as? Bool) == true {
                    let canonical = knownNames[k.lowercased()] ?? k
                    if !mastered.contains(canonical) {
                        mastered.insert(canonical)
                        count += 1
                    }
                }
            }
            if count > 0 { saveMastered(); return count }
        }

        // Plain newline or CSV item names
        for raw in text.components(separatedBy: .newlines) {
            let col = raw.split(separator: ",").first.map(String.init)?.trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) ?? ""
            guard !col.isEmpty else { continue }
            if let match = knownNames[col.lowercased()], !mastered.contains(match) {
                mastered.insert(match)
                count += 1
            }
        }
        if count > 0 { saveMastered() }
        return count
    }

    func progress(using store: DataStore? = nil) -> MasteryRankProgress {
        let store = store ?? DataStore.shared
        var equipXP = 0
        var total = 0
        var count = 0
        var pMastered = 0
        let primeIDs = Set(store.sets.map(\.id))

        for eq in catalogue {
            total += eq.masteryXP
            if mastered.contains(eq.name) {
                equipXP += eq.masteryXP
                count += 1
                if eq.isPrime { pMastered += 1 }
            } else if let r = partialRanks[eq.name], r > 0 {
                equipXP += min(eq.maxRank, r) * eq.xpPerRank
            }
        }
        // Also count any mastered Prime set IDs if catalogue hasn't been seeded yet.
        if catalogue.isEmpty {
            pMastered = primeIDs.filter { mastered.contains($0) }.count
        }
        let primesTotal = max(primeIDs.count, catalogue.filter(\.isPrime).count)
        let effectiveXP = max(equipXP + bonusMasteryXP, overrideTotalXP ?? 0)
        let bonusXP = max(0, effectiveXP - equipXP)
        let r = MasteryMath.rank(forXP: effectiveXP)
        let remaining = max(0, r.spanForNext - r.intoRank)

        return MasteryRankProgress(rank: r.rank,
                                   rankLabel: r.label,
                                   nextRankLabel: r.nextLabel,
                                   earnedXP: effectiveXP,
                                   equipmentXP: equipXP,
                                   bonusXP: bonusXP,
                                   totalAvailableXP: total,
                                   xpIntoCurrentRank: r.intoRank,
                                   xpNeededForNextRank: r.spanForNext,
                                   xpRemainingToNextRank: remaining,
                                   masteredCount: count,
                                   totalCount: catalogue.count,
                                   primesMastered: pMastered,
                                   primesTotal: primesTotal)
    }

    // MARK: Missing Primes Analyzer (AlecaFrame Prime Progress)

    func primeChecklist(store: DataStore, inventory: InventoryStore) -> [PrimeProgressRow] {
        let eqByName = Dictionary(uniqueKeysWithValues: catalogue.map { ($0.name, $0) })

        return store.sets.map { pSet in
            let eq = eqByName[pSet.id]
            let isM = mastered.contains(pSet.id)
            let pRank = partialRanks[pSet.id]
            let xp = eq?.masteryXP ?? (["Warframes", "Archwing", "Sentinels"].contains(pSet.type) ? 6_000 : 3_000)
            let mr = eq?.masteryReq ?? 0

            var ownedUnits = 0
            var reqUnits = 0
            var finishPlat = 0.0
            var ownedRelicSum = 0
            var anyUnvaultedForMissing = false
            var partRows: [PrimePartStatus] = []

            for part in pSet.parts {
                let req = max(1, part.requiredCount)
                let have = inventory.ownedCount(for: part.name)
                let used = min(req, have)
                let miss = max(0, req - used)
                ownedUnits += used
                reqUnits += req

                let unitPlat = store.priceMap[part.name]?.plat ?? store.items[part.name]?.plat
                let cost = Double(miss) * (unitPlat ?? 0)
                finishPlat += cost

                let dropping = store.relicsDropping(part.name)
                let unvaultedIDs = dropping.filter { !$0.relic.vaulted }.map(\.relic.id)
                let ownedRelics: [OwnedRelicMatch] = dropping.compactMap { rel, rar in
                    let rc = inventory.ownedCount(for: "\(rel.id) Relic")
                    guard rc > 0 else { return nil }
                    return OwnedRelicMatch(relicID: rel.id, ownedCount: rc, rarity: rar, vaulted: rel.vaulted)
                }
                if miss > 0 {
                    ownedRelicSum += ownedRelics.reduce(0) { $0 + $1.ownedCount }
                    if !unvaultedIDs.isEmpty { anyUnvaultedForMissing = true }
                }

                partRows.append(PrimePartStatus(part: part,
                                                shortLabel: MasteryMath.shortPartName(part.name, setID: pSet.id, requiredCount: req),
                                                ownedCount: have,
                                                missingCount: miss,
                                                unitPlat: unitPlat,
                                                missingPlatCost: cost,
                                                ownedRelics: ownedRelics,
                                                unvaultedRelics: unvaultedIDs))
            }

            let fullSetPlat = store.priceMap[pSet.setMarketName]?.plat
            // If buying the complete set on market is cheaper than buying all missing parts individually, cap at set price.
            let bestFinishPlat: Double
            if ownedUnits == 0, let sp = fullSetPlat, sp > 0, finishPlat > 0 {
                bestFinishPlat = min(sp, finishPlat)
            } else {
                bestFinishPlat = finishPlat
            }

            return PrimeProgressRow(primeSet: pSet,
                                    masteryXP: xp,
                                    masteryReq: mr,
                                    isMastered: isM,
                                    partialRank: pRank,
                                    ownedUnits: ownedUnits,
                                    requiredUnits: reqUnits,
                                    isReadyToCraft: reqUnits > 0 && ownedUnits >= reqUnits,
                                    platToFinish: bestFinishPlat,
                                    fullSetPlat: fullSetPlat,
                                    ownedRelicsForMissingCount: ownedRelicSum,
                                    hasUnvaultedRelicsForMissing: anyUnvaultedForMissing,
                                    parts: partRows)
        }
    }

    // MARK: Easiest Mastery Rank-Up Advisor ("What's easiest next & HOW to get it")

    func masteryRecommendations(store: DataStore, inventory: InventoryStore) -> [MasteryRecommendation] {
        let prog = progress(using: store)
        let playerMR = prog.rank
        let primeMap = Dictionary(uniqueKeysWithValues: primeChecklist(store: store, inventory: inventory).map { ($0.primeSet.id, $0) })

        var out: [MasteryRecommendation] = []
        for eq in catalogue where !mastered.contains(eq.name) {
            let curRank = partialRanks[eq.name] ?? 0
            let remXP = max(0, (eq.maxRank - curRank) * eq.xpPerRank)
            guard remXP > 0 else { continue }

            let mrLocked = playerMR > 0 && eq.masteryReq > playerMR
            let unmasteredConsumers = eq.usedToCraft.filter { !mastered.contains($0) }
            let xpBonus = eq.masteryXP >= 6_000 ? 6.0 : 0.0
            let partialBonus = curRank > 0 ? 7.0 : 0.0

            var kind: AcquisitionKind
            var score: Double
            var badge: String
            var steps: [String] = []
            var finishPlat: Double?

            if let pRow = primeMap[eq.name] {
                finishPlat = pRow.platToFinish
                if pRow.isReadyToCraft {
                    kind = .readyToCraft
                    score = 96.0 + xpBonus + partialBonus
                    badge = "All \(pRow.requiredUnits) parts owned!"
                    steps = [
                        "You already own every required blueprint/part for \(eq.name)!",
                        "Open your Orbiter Foundry, craft the components (12h) and main blueprint (72h for Warframes, 12h for weapons).",
                        "Level to Rank 30 for +\(remXP.formatted()) Mastery XP."
                    ]
                } else if pRow.platToFinish > 0 && pRow.platToFinish <= 22 || (pRow.ownedUnits > 0 && Double(pRow.ownedUnits) / Double(max(1, pRow.requiredUnits)) >= 0.5) {
                    kind = .cheapOrClosePrime
                    let completionBoost = (Double(pRow.ownedUnits) / Double(max(1, pRow.requiredUnits))) * 10.0
                    let cheapBoost = max(0, 14.0 - pRow.platToFinish * 0.45)
                    let relicBoost = pRow.ownedRelicsForMissingCount > 0 ? 4.0 : 0.0
                    score = 76.0 + completionBoost + cheapBoost + relicBoost + xpBonus + partialBonus
                    badge = "\(pRow.ownedUnits)/\(pRow.requiredUnits) parts · ~\(Int(pRow.platToFinish.rounded()))p to finish"
                    let missingNames = pRow.parts.filter { $0.missingCount > 0 }.map { "\($0.part.name) (~\(fmtPlat($0.unitPlat)))" }
                    steps.append("Missing: \(missingNames.joined(separator: ", ")).")
                    if pRow.ownedRelicsForMissingCount > 0 {
                        let rList = pRow.parts.flatMap(\.ownedRelics).prefix(4).map { "\($0.relicID) (×\($0.ownedCount))" }
                        steps.append("Crack relics you already own: \(rList.joined(separator: ", ")).")
                    }
                    steps.append("Or buy just the missing part(s) on warframe.market for ~\(Int(pRow.platToFinish.rounded())) plat (+\(remXP.formatted()) XP).")
                } else if !pRow.primeSet.vaulted || pRow.hasUnvaultedRelicsForMissing || pRow.ownedRelicsForMissingCount > 0 {
                    kind = .farmablePrime
                    score = 68.0 + (pRow.ownedRelicsForMissingCount > 0 ? 6.0 : 0.0) + xpBonus + partialBonus
                    badge = pRow.ownedRelicsForMissingCount > 0
                        ? "\(pRow.ownedRelicsForMissingCount) owned relics · ~\(Int(pRow.platToFinish.rounded()))p"
                        : "Unvaulted · ~\(Int(pRow.platToFinish.rounded()))p"
                    steps.append("\(eq.name) is unvaulted (or you own relics for it). You have \(pRow.ownedUnits)/\(pRow.requiredUnits) parts.")
                    let rels = pRow.parts.filter { $0.missingCount > 0 }.flatMap(\.unvaultedRelics).prefix(5)
                    if !rels.isEmpty {
                        steps.append("Farm & crack unvaulted relics: \(rels.joined(separator: ", ")).")
                    }
                    if pRow.platToFinish > 0 {
                        steps.append("Or buy the missing parts from players for ~\(Int(pRow.platToFinish.rounded())) plat.")
                    }
                } else {
                    kind = .vaultedPrime
                    let platPenalty = min(30.0, pRow.platToFinish * 0.22)
                    score = max(25.0, 62.0 - platPenalty + xpBonus + partialBonus)
                    badge = "Vaulted · ~\(Int(pRow.platToFinish.rounded()))p"
                    steps = [
                        "\(eq.name) is currently vaulted (\(pRow.ownedUnits)/\(pRow.requiredUnits) parts owned).",
                        "Fastest route: buy the missing parts (or complete set) on warframe.market for ~\(Int(pRow.platToFinish.rounded())) plat, or wait for Varzia's Prime Resurgence rotation."
                    ]
                }
            } else if let creditPrice = MasteryMath.instantCreditMarketItems[eq.name] {
                kind = .instantCredits
                score = 95.0 + partialBonus
                badge = "\(creditPrice.formatted()) Cr · Instant!"
                steps = [
                    "Open the Market console at the front right of your Orbiter.",
                    "Search \"\(eq.name)\" and buy it directly for \(creditPrice.formatted()) Credits — it arrives PRE-BUILT with zero Foundry wait!",
                    "Equip and rank to 30 in Sanctuary Onslaught or Hydron for +3,000 XP."
                ]
            } else if let lab = eq.clanLab ?? (MasteryMath.tennoLabFramesAndArchwings.contains(eq.name) ? "Tenno Lab" : nil) {
                kind = .clanDojo
                score = 78.0 + xpBonus + partialBonus
                let bpCr = eq.bpCost ?? 35_000
                badge = "Dojo \(lab) (Credits)"
                steps = [
                    "Fast-travel to the \(lab) in your Clan Dojo (Esc → Fast Travel → \(lab)).",
                    "Replicate the \(eq.name) blueprint\(eq.category == "Warframes" || eq.category == "Archwing" ? " + Systems, Chassis & Neuroptics/Wings blueprints" : "") for ~\(bpCr.formatted()) Credits (no Platinum needed).",
                    "Craft in your Orbiter Foundry\(weaponIngredientStep(eq)) and rank to 30 for +\(remXP.formatted()) XP."
                ]
            } else if let drops = store.equipmentDrops[eq.name], !drops.isEmpty {
                kind = .bossOrMission
                let bestChance = drops.first?.chance ?? 10
                let chanceBonus = min(10.0, bestChance * 0.25)
                score = 68.0 + chanceBonus + xpBonus + partialBonus
                let firstPlace = drops.first.map { shortDropPlace($0.place) } ?? "Mission drop"
                badge = firstPlace
                if let bpCr = eq.bpCost {
                    steps.append("Buy the main \(eq.name) Blueprint from the Orbiter Market console for \(bpCr.formatted()) Credits.")
                }
                for d in drops.prefix(4) {
                    steps.append("Farm \(d.place) (\(String(format: "%.1f%%", d.chance))).")
                }
            } else if let bpCr = eq.bpCost {
                kind = .marketBlueprint
                score = 84.0 + xpBonus + partialBonus
                badge = "Market BP · \(bpCr.formatted()) Cr"
                steps = [
                    "Open the Market console in your Orbiter, search \"\(eq.name)\", and click the Blueprint button (\(bpCr.formatted()) Credits — don't pay Platinum!).",
                    "Craft in your Foundry (\((eq.buildPrice ?? 15_000).formatted()) Cr\(weaponIngredientStep(eq))).",
                    "Level to Rank 30 for +\(remXP.formatted()) XP."
                ]
            } else {
                kind = .specialOrAdversary
                score = 42.0 + xpBonus + partialBonus
                badge = specialSourceBadge(for: eq.name)
                steps = specialSourceSteps(for: eq)
            }

            if !unmasteredConsumers.isEmpty {
                steps.append("⚠︎ KEEP AFTER RANK 30: \(eq.name) is consumed as a Foundry ingredient to craft \(unmasteredConsumers.joined(separator: ", ")).")
            }

            if mrLocked {
                score -= 55.0
            }

            out.append(MasteryRecommendation(equipment: eq,
                                             kind: kind,
                                             easeScore: max(1, min(100, score)),
                                             remainingXP: remXP,
                                             currentRank: curRank,
                                             badgeText: badge,
                                             howToSteps: steps,
                                             platToFinish: finishPlat,
                                             mrLocked: mrLocked,
                                             keepForCrafting: unmasteredConsumers))
        }

        return out.sorted {
            if abs($0.easeScore - $1.easeScore) > 0.05 { return $0.easeScore > $1.easeScore }
            if $0.remainingXP != $1.remainingXP { return $0.remainingXP > $1.remainingXP }
            return $0.equipment.name < $1.equipment.name
        }
    }

    /// Picks the exact shortest shopping list of easy, unlocked items that reaches your next Mastery Rank!
    func fastestPlanToNextRank(store: DataStore, inventory: InventoryStore) -> [MasteryRecommendation] {
        let needed = progress(using: store).xpRemainingToNextRank
        guard needed > 0 else { return [] }
        let recs = masteryRecommendations(store: store, inventory: inventory).filter { !$0.mrLocked }
        var plan: [MasteryRecommendation] = []
        var acc = 0
        for r in recs {
            plan.append(r)
            acc += r.remainingXP
            if acc >= needed || plan.count >= 12 { break }
        }
        return plan
    }

    private func weaponIngredientStep(_ eq: MasteryEquipment) -> String {
        let names = Set(catalogue.map(\.name))
        let reqWeapons = eq.components.filter { names.contains($0.name) && $0.name != eq.name }
        guard !reqWeapons.isEmpty else { return "" }
        let desc = reqWeapons.map { "\($0.count)× \($0.name)" }.joined(separator: " + ")
        return " — requires pre-built \(desc)"
    }

    private func shortDropPlace(_ full: String) -> String {
        if let colon = full.firstIndex(of: ":") {
            let place = full[full.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            return String(place.split(separator: ",").first ?? Substring(place))
        }
        return full
    }

    private func specialSourceBadge(for name: String) -> String {
        if name.hasPrefix("Kuva ") { return "Kuva Lich (4,000 XP)" }
        if name.hasPrefix("Tenet ") { return "Sister of Parvos (4,000 XP)" }
        if name.hasPrefix("Coda ") { return "Technocyte Coda (4,000 XP)" }
        if name.hasPrefix("Prisma ") { return "Baro Ki'Teer" }
        if name.contains("Wraith") || name.contains("Vandal") { return "Invasion / Onslaught" }
        if name.hasPrefix("Vaykor ") || name.hasPrefix("Telos ") || name.hasPrefix("Synoid ")
            || name.hasPrefix("Secura ") || name.hasPrefix("Rakta ") || name.hasPrefix("Sancti ") {
            return "Syndicate (100–125k Standing)"
        }
        if name.hasPrefix("Dex ") { return "Anniversary Alert" }
        return "Quest / Syndicate / Wiki"
    }

    private func specialSourceSteps(for eq: MasteryEquipment) -> [String] {
        let n = eq.name
        if n.hasPrefix("Kuva ") {
            return [
                "Spawn a Kuva Larvling on Saturn/Cassini (Capture, level 20+ Grineer) until \(n) appears above its head, then Mercy-parazon it.",
                "Defeat your Kuva Lich with Requiem mods to claim \(n) pre-built in your Foundry.",
                "Note: reaches Rank 40 (+1,000 extra XP beyond 30) by applying 5 Forma (+2 max ranks per Forma)."
            ]
        }
        if n.hasPrefix("Tenet ") {
            return [
                "Obtained by defeating a Sister of Parvos (Granum Void on Corpus Ship missions) or bought for Corrupted Holokeys from Ergo Glast in any Relay (Perrin Sequence room).",
                "Reaches Rank 40 (4,000 total XP) with 5 Forma."
            ]
        }
        if n.hasPrefix("Coda ") {
            return [
                "Earn Live Heartcells from vanquishing a Technocyte Coda in Höllvania (1999) and trade them with Eleanor Nightingale in the Höllvania Central Mall.",
                "Reaches Rank 40 (4,000 total XP) with 5 Forma."
            ]
        }
        if n.hasPrefix("Prisma ") {
            return ["Sold by Baro Ki'Teer (Void Trader) on fortnightly Relay visits for Ducats + Credits, or tradeable unranked from other players on warframe.market."]
        }
        if n.contains("Wraith") || n.contains("Vandal") {
            return ["Parts drop from Star Chart Invasions (check the Invasion bar in Navigation) or Sanctuary Onslaught; complete sets are also tradeable on warframe.market."]
        }
        return ["Acquired from a Quest, Syndicate vendor, or Open World hub. Click 'Open Warframe Wiki' below for the exact vendor or quest step."]
    }

    // MARK: Crafting Tree Helpers

    func componentStatus(for eq: MasteryEquipment, inventory: InventoryStore) -> [(component: CraftingComponent, owned: Int)] {
        eq.components.map { c in
            (c, inventory.ownedCount(for: c.name))
        }
    }

    func isReadyToCraft(_ eq: MasteryEquipment, inventory: InventoryStore) -> Bool {
        guard !eq.components.isEmpty else { return false }
        let tracked = eq.components.filter { $0.name.contains("Prime") || $0.name.contains("Blueprint") }
        guard !tracked.isEmpty else { return false }
        return tracked.allSatisfy { c in
            inventory.ownedCount(for: c.name) >= c.count
        }
    }

    /// Evaluates T-028 Foundry filters (ready to build, enough mastery, used for crafting, favourite, vaulted).
    func matchesFoundryFilter(_ eq: MasteryEquipment, filter: FoundryFilter, playerMR: Int, inventory: InventoryStore) -> Bool {
        if filter.readyToBuildOnly && !isReadyToCraft(eq, inventory: inventory) { return false }
        if filter.enoughMasteryOnly && playerMR > 0 && eq.masteryReq > playerMR { return false }
        if filter.usedForCraftingOnly && eq.usedToCraft.isEmpty { return false }
        if filter.favoritesOnly && !favorites.contains(eq.name) { return false }
        if filter.vaultedOnly && !eq.vaulted { return false }
        return true
    }

    /// Computes crafting tree totals (blueprints needed, resources, credits, min parallel vs max sequential build time) (T-028).
    func craftingTotals(for eq: MasteryEquipment, inventory: InventoryStore) -> FoundryCraftingTotals {
        let catByName = Dictionary(uniqueKeysWithValues: catalogue.map { ($0.name, $0) })
        let mainBuildTime: Int = {
            if let t = eq.buildTimeSeconds, t >= 0 { return t }
            if MasteryMath.instantCreditMarketItems[eq.name] != nil { return 0 }
            if eq.category == "Warframes" { return 72 * 3600 }
            return 12 * 3600
        }()

        var blueprintsNeeded = 0
        var resourcesNeeded = 0
        var totalCredits = (eq.bpCost ?? 0) + (eq.buildPrice ?? (MasteryMath.instantCreditMarketItems[eq.name] ?? 0))
        var maxSubTime = 0
        var sumSubTime = 0

        for c in eq.components {
            let owned = inventory.ownedCount(for: c.name)
            let missing = max(0, c.count - owned)
            let subItem = catByName[c.name]
            let isCraftedFramePart = c.name.contains("Chassis") || c.name.contains("Neuroptics")
                || c.name.contains("Systems") || c.name.contains("Harness") || c.name.contains("Wings")
            let isBPOrPrime = c.name.contains("Blueprint") || c.name.contains("Prime") || subItem != nil || isCraftedFramePart

            if isBPOrPrime {
                blueprintsNeeded += missing
            } else {
                resourcesNeeded += 1
            }

            let subTime = c.buildTimeSeconds ?? subItem?.buildTimeSeconds ?? (isCraftedFramePart ? 12 * 3600 : 0)
            if subTime > 0 {
                maxSubTime = max(maxSubTime, subTime)
                sumSubTime += subTime * c.count
            }

            let subCost = c.buildPrice ?? subItem?.buildPrice ?? (isCraftedFramePart ? 15_000 : 0)
            totalCredits += subCost * c.count
        }

        return FoundryCraftingTotals(blueprintsNeeded: blueprintsNeeded,
                                     resourcesNeeded: resourcesNeeded,
                                     totalCredits: totalCredits,
                                     minBuildTimeSeconds: maxSubTime + mainBuildTime,
                                     maxBuildTimeSeconds: sumSubTime + mainBuildTime)
    }

    // MARK: Persistence

    private func loadLocal() {
        if let d = try? Data(contentsOf: masteredURL),
           let dec = try? JSONDecoder().decode(Set<String>.self, from: d) {
            mastered = dec
        }
        if let d = try? Data(contentsOf: partialURL),
           let dec = try? JSONDecoder().decode([String: Int].self, from: d) {
            partialRanks = dec
        }
        if let d = try? Data(contentsOf: favoritesURL),
           let dec = try? JSONDecoder().decode(Set<String>.self, from: d) {
            favorites = dec
        }
        if let d = try? Data(contentsOf: cacheURL),
           let dec = try? JSONDecoder().decode([MasteryEquipment].self, from: d), !dec.isEmpty {
            applyCatalogue(dec)
        }
    }

    private func saveFavorites() {
        if let d = try? JSONEncoder().encode(favorites) {
            try? d.write(to: favoritesURL, options: .atomic)
        }
    }

    private func saveMastered() {
        if let d = try? JSONEncoder().encode(mastered) {
            try? d.write(to: masteredURL, options: .atomic)
        }
        if let pd = try? JSONEncoder().encode(partialRanks) {
            try? pd.write(to: partialURL, options: .atomic)
        }
    }
}
