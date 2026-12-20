// Loads and caches WFInfo's public price and relic feeds, WFCD's relic drop tables,
// localized item names, relic EV/ducat maths, pick-advisor ranking and price search.

import Foundation
import SwiftUI

// MARK: - Models

enum Rarity: String, Hashable, Sendable {
    case common, uncommon, rare

    var label: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .common: return Color(red: 0.80, green: 0.55, blue: 0.35)
        case .uncommon: return Color(white: 0.80)
        case .rare: return .yellow
        }
    }
}

enum Refinement: String, CaseIterable, Identifiable, Sendable {
    case intact, exceptional, flawless, radiant

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// Chance of ONE specific item of the given rarity dropping.
    func chance(_ r: Rarity) -> Double {
        switch (self, r) {
        case (.intact, .common): return 0.2533
        case (.intact, .uncommon): return 0.11
        case (.intact, .rare): return 0.02
        case (.exceptional, .common): return 0.2333
        case (.exceptional, .uncommon): return 0.13
        case (.exceptional, .rare): return 0.04
        case (.flawless, .common): return 0.20
        case (.flawless, .uncommon): return 0.17
        case (.flawless, .rare): return 0.06
        case (.radiant, .common): return 0.1667
        case (.radiant, .uncommon): return 0.20
        case (.radiant, .rare): return 0.10
        }
    }
}

struct RewardItem: Hashable, Sendable {
    let name: String
    var plat: Double?
    var volume: Int?
    var ducats: Int?
    var vaulted: Bool
}

struct Drop: Hashable, Sendable {
    let rarity: Rarity
    let name: String
}

struct Relic: Identifiable, Sendable {
    let id: String          // e.g. "Axi A1"
    let vaulted: Bool
    let drops: [Drop]
}

struct PrimeSetPart: Hashable, Sendable {
    let name: String        // canonical name, e.g. "Ash Prime Systems Blueprint"
    let requiredCount: Int
    let ducats: Int?
    let vaulted: Bool
}

struct PrimeSet: Identifiable, Hashable, Sendable {
    let id: String          // e.g. "Ash Prime"
    var setMarketName: String { "\(id) Set" }
    let type: String        // e.g. "Warframes", "Melee"
    let vaulted: Bool
    let parts: [PrimeSetPart]
}

struct FarmSource: Codable, Hashable, Sendable, Identifiable {
    var id: String { "\(place)|\(refinement ?? "")|\(String(format: "%.2f", chance))" }
    let place: String
    let rarity: String
    let chance: Double      // percentage, 0–100
    let refinement: String? // non-nil when dropped pre-refined (e.g. "Radiant" in ESO)
}

enum PickMode: String, CaseIterable, Identifiable, Sendable {
    case cheap, best, ducats
    var id: String { rawValue }
    var short: String {
        switch self {
        case .cheap: return "Cheap run"
        case .best: return "Best crack"
        case .ducats: return "Ducat run"
        }
    }
    var explanation: String {
        switch self {
        case .cheap:
            return "Recommends your least valuable relic, so you burn as little plat as possible and hope your squad opens something better."
        case .best:
            return "Recommends the relic with the highest average plat per crack."
        case .ducats:
            return "Recommends the relic with the highest average ducats per crack for Baro Ki'Teer, and highlights high-ducat rewards."
        }
    }
}

enum GameLanguage: String, CaseIterable, Identifiable, Sendable {
    case en = "en"
    case de = "de"
    case fr = "fr"
    case es = "es"
    case it = "it"
    case pt = "pt"
    case pl = "pl"
    case ru = "ru"
    case uk = "uk"
    case ko = "ko"
    case zhHans = "zh-hans"
    case zhHant = "zh-hant"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .en: return "English"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .es: return "Español"
        case .it: return "Italiano"
        case .pt: return "Português"
        case .pl: return "Polski"
        case .ru: return "Русский"
        case .uk: return "Українська"
        case .ko: return "한국어"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        }
    }

    var visionCodes: [String] {
        switch self {
        case .en: return ["en-US"]
        case .de: return ["de-DE", "en-US"]
        case .fr: return ["fr-FR", "en-US"]
        case .es: return ["es-ES", "en-US"]
        case .it: return ["it-IT", "en-US"]
        case .pt: return ["pt-BR", "en-US"]
        case .pl: return ["pl-PL", "en-US"]
        case .ru: return ["ru-RU", "en-US"]
        case .uk: return ["uk-UA", "en-US"]
        case .ko: return ["ko-KR", "en-US"]
        case .zhHans: return ["zh-Hans", "en-US"]
        case .zhHant: return ["zh-Hant", "en-US"]
        }
    }
}

/// Everything a relic-picker label needs, worked out ahead of time.
struct RelicSpot: Identifiable {
    let id = UUID()
    let name: String
    let vaulted: Bool
    let bestName: String
    let bestPlat: Double?
    let bestRarity: Rarity
    let bestChanceIntact: Double
    let bestChanceRadiant: Double
    let refinement: Refinement?
    let value: Double          // what cracking it "costs" you in plat
    let ducatValue: Double     // average ducats per crack
    let mode: PickMode
    let rank: Int              // 1 = recommended for the current pick mode
    let isPick: Bool
    let tier: Int              // 0 cheap (green), 1 medium (yellow), 2 valuable (red), relative to what's on screen
    let rect: CGRect
}

struct DetailRow: Identifiable {
    let id = UUID()
    let rarity: Rarity
    let name: String
    let plat: Double?
    let ducats: Int?
    let chances: [Double]      // intact, exceptional, flawless, radiant
}

/// The card shown for the relic you've clicked on in-game.
struct RelicDetailInfo {
    let name: String
    let vaulted: Bool
    let refinement: Refinement?
    let rows: [DetailRow]
    let evs: [Double]          // intact, exceptional, flawless, radiant (plat)
    let ducatEvs: [Double]     // intact, exceptional, flawless, radiant (ducats)
    let evShare: Double
    let relicPlat: Double?
    let farmSources: [FarmSource]
    let verdict: String
    let rect: CGRect
}

func shortName(_ n: String) -> String {
    n.replacingOccurrences(of: " Blueprint", with: " BP")
}

struct IndexEntry: Sendable {
    let norm: [UInt8]
    let name: String
}

struct PriceRow: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let plat: Double?
    let volume: Int?
    let ducats: Int?

    var slug: String { Self.marketSlug(for: name) }

    static func marketSlug(for name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: "&", with: "and")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
    }

    var marketURL: URL {
        URL(string: "https://warframe.market/items/\(slug)") ?? URL(string: "https://warframe.market")!
    }
}

func fmtPlat(_ p: Double?) -> String {
    guard let p else { return "– plat" }
    if p >= 10 { return "\(Int(p.rounded())) plat" }
    return String(format: "%.1f plat", p)
}

private func num(_ v: Any?) -> Double? {
    if let d = v as? Double { return d }
    if let i = v as? Int { return Double(i) }
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}

// MARK: - WFCD Drop Table Parser

enum DropTableParser {
    private static let refinementSuffixes = ["Intact", "Exceptional", "Flawless", "Radiant"]

    private static let equipmentDropSuffixes = [
        " Blueprint", " Chassis", " Neuroptics", " Systems", " Barrel", " Receiver",
        " Stock", " Blade", " Hilt", " Handle", " Gauntlet", " Link", " String",
        " Grip", " Upper Limb", " Lower Limb", " Pouch", " Stars", " Carapace",
        " Cerebrum", " Harness", " Wings", " Cortex", " Guard", " Boot", " Disc"
    ]

    /// Parses WFCD's `all.slim.json` (`[{place, item, rarity, chance}]`) into farm locations
    /// keyed by relic ID (e.g. `"Lith S18"` or `"Requiem Eterna"`).
    static func parseSlimJSON(_ data: Data) -> [String: [FarmSource]] {
        parseAllDrops(data).relics
    }

    /// Parses both relic farm locations and non-Prime Warframe/Weapon part mission drops
    /// from WFCD's `all.slim.json` in a single pass.
    static func parseAllDrops(_ data: Data) -> (relics: [String: [FarmSource]], equipment: [String: [FarmSource]]) {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return ([:], [:])
        }
        var relicGrouped: [String: Set<FarmSource>] = [:]
        var equipGrouped: [String: Set<FarmSource>] = [:]

        for entry in arr {
            guard let item = entry["item"] as? String,
                  let rawPlace = entry["place"] as? String else { continue }
            let chance = num(entry["chance"]) ?? 0
            guard chance > 0 else { continue }
            let rarity = (entry["rarity"] as? String) ?? "Common"
            let cleanPlace = stripHTML(rawPlace)

            if item.contains("Relic") {
                let (relicID, ref) = parseRelicItemName(item)
                guard !relicID.isEmpty else { continue }
                let src = FarmSource(place: cleanPlace, rarity: rarity, chance: chance, refinement: ref)
                relicGrouped[relicID, default: []].insert(src)
            } else if !item.contains("Prime"),
                      equipmentDropSuffixes.contains(where: { item.hasSuffix($0) }) {
                let src = FarmSource(place: "\(item): \(cleanPlace)", rarity: rarity, chance: chance, refinement: nil)
                let owner = ownerEquipmentName(fromDropItem: item)
                if !owner.isEmpty {
                    equipGrouped[owner, default: []].insert(src)
                }
            }
        }

        func sortMap(_ m: [String: Set<FarmSource>]) -> [String: [FarmSource]] {
            var res: [String: [FarmSource]] = [:]
            for (k, set) in m {
                res[k] = Array(set.sorted {
                    if abs($0.chance - $1.chance) > 0.001 { return $0.chance > $1.chance }
                    return $0.place < $1.place
                }.prefix(16))
            }
            return res
        }

        return (sortMap(relicGrouped), sortMap(equipGrouped))
    }

    static func ownerEquipmentName(fromDropItem item: String) -> String {
        var s = item.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix(" Blueprint") {
            s = String(s.dropLast(" Blueprint".count))
        }
        for suffix in equipmentDropSuffixes where suffix != " Blueprint" && s.hasSuffix(suffix) {
            s = String(s.dropLast(suffix.count))
            break
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func parseRelicItemName(_ item: String) -> (relicID: String, refinement: String?) {
        var s = item.trimmingCharacters(in: .whitespacesAndNewlines)
        var foundRef: String?
        for r in refinementSuffixes {
            let tag = "(\(r))"
            if s.hasSuffix(tag) {
                foundRef = r
                s = String(s.dropLast(tag.count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        if s.hasSuffix(" Relic") {
            s = String(s.dropLast(" Relic".count)).trimmingCharacters(in: .whitespaces)
        }
        return (s, foundRef)
    }

    static func stripHTML(_ s: String) -> String {
        guard s.contains("<") else { return s }
        var out = ""
        out.reserveCapacity(s.count)
        var inside = false
        for ch in s {
            if ch == "<" { inside = true; continue }
            if ch == ">" { inside = false; continue }
            if !inside { out.append(ch) }
        }
        return out
    }
}

// MARK: - Store

/// Loads WFInfo's public data feeds and WFCD's drop tables:
///  - prices: warframe.market averages + 48h volume, refreshed every ~2 hours
///  - filtered_items: every relic's contents, prime sets, ducat values and vaulted status
///  - drops.warframestat.us/data/all.slim.json: mission/bounty drop chances for each relic
@MainActor
final class DataStore: ObservableObject {
    static let shared = DataStore()

    @Published private(set) var items: [String: RewardItem] = [:]
    @Published private(set) var relics: [Relic] = []
    @Published private(set) var relicByID: [String: Relic] = [:]
    @Published private(set) var sets: [PrimeSet] = []
    @Published private(set) var relicDrops: [String: [FarmSource]] = [:]
    @Published private(set) var equipmentDrops: [String: [FarmSource]] = [:]
    @Published private(set) var statusText = "Prices: loading…"
    @Published private(set) var dropsStatusText = "Drop tables: loading…"

    private(set) var priceMap: [String: (plat: Double, vol: Int)] = [:]
    private var dropIndex: [String: [(relic: Relic, rarity: Rarity)]] = [:]
    /// Goes up each time relic and set data is reloaded, so views can tell when cached maths is stale.
    private(set) var relicDataVersion = 0
    private(set) var matchIndex: [IndexEntry] = []
    /// Includes prime sets, relics and all tradeable items for Inventory / Profile grid scanning.
    private(set) var fullGridIndex: [IndexEntry] = []
    private(set) var customWords: [String] = []
    private var localizedAliases: [String: String] = [:]   // localized name -> canonical English name
    private(set) var activeLanguage: GameLanguage = .en

    /// Optional callback invoked each time fresh prices arrive (used by AlertStore).
    var onPricesUpdated: (([String: (plat: Double, vol: Int)]) -> Void)?

    private let pricesURL = URL(string: "https://api.warframestat.us/wfinfo/prices")!
    private let itemsURL = URL(string: "https://api.warframestat.us/wfinfo/filtered_items")!
    private let dropsInfoURL = URL(string: "https://drops.warframestat.us/data/info.json")!
    private let dropsSlimURL = URL(string: "https://drops.warframestat.us/data/all.slim.json")!
    private var refreshTimer: Timer?

    static var appSupportDir: URL {
        let d = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/RelicLens")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private var cacheDir: URL { Self.appSupportDir }

    static var userAgent: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.4"
        return "RelicLens/\(v)"
    }

    func start() {
        let p = cacheDir.appendingPathComponent("prices.json")
        let f = cacheDir.appendingPathComponent("filtered_items.json")
        if let pd = try? Data(contentsOf: p), let fd = try? Data(contentsOf: f) {
            apply(prices: pd, filtered: fd, source: "cached")
        }
        let cachedDrops = cacheDir.appendingPathComponent("relic_drops_parsed.json")
        if let dd = try? Data(contentsOf: cachedDrops),
           let parsed = try? JSONDecoder().decode([String: [FarmSource]].self, from: dd) {
            relicDrops = parsed
            dropsStatusText = "Drop tables: \(parsed.count) relics (cached)"
        }
        let cachedEquipDrops = cacheDir.appendingPathComponent("equipment_drops_parsed.json")
        if let ed = try? Data(contentsOf: cachedEquipDrops),
           let parsedEq = try? JSONDecoder().decode([String: [FarmSource]].self, from: ed) {
            equipmentDrops = parsedEq
        }
        let savedLang = GameLanguage(rawValue: UserDefaults.standard.string(forKey: "gameLanguage") ?? "en") ?? .en
        if savedLang != .en {
            Task { await setLanguage(savedLang) }
        }
        Task {
            await refresh()
            await refreshDropTables()
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2 * 3600, repeats: true) { _ in
            Task { @MainActor in
                await DataStore.shared.refresh()
                await DataStore.shared.refreshDropTables()
            }
        }
    }

    private func makeRequest(_ url: URL, headers: [String: String] = [:]) -> URLRequest {
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 30
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return req
    }

    func refresh() async {
        do {
            async let p = URLSession.shared.data(for: makeRequest(pricesURL))
            async let f = URLSession.shared.data(for: makeRequest(itemsURL))
            let (pd, _) = try await p
            let (fd, _) = try await f
            try? pd.write(to: cacheDir.appendingPathComponent("prices.json"))
            try? fd.write(to: cacheDir.appendingPathComponent("filtered_items.json"))
            apply(prices: pd, filtered: fd, source: "updated")
            onPricesUpdated?(priceMap)
        } catch {
            if items.isEmpty {
                statusText = "Prices: couldn't download (\(error.localizedDescription))"
            } else if !statusText.hasSuffix("(refresh failed)") {
                statusText += " (refresh failed)"
            }
        }
    }

    /// Downloads WFCD's public drop table only when `info.json`'s hash has changed.
    func refreshDropTables() async {
        let hashFile = cacheDir.appendingPathComponent("relic_drops_hash.txt")
        let parsedFile = cacheDir.appendingPathComponent("relic_drops_parsed.json")
        let equipParsedFile = cacheDir.appendingPathComponent("equipment_drops_parsed.json")
        do {
            let (infoData, _) = try await URLSession.shared.data(for: makeRequest(dropsInfoURL))
            let remoteHash = ((try? JSONSerialization.jsonObject(with: infoData)) as? [String: Any])?["hash"] as? String
            let localHash = (try? String(contentsOf: hashFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let remoteHash, remoteHash == localHash, !relicDrops.isEmpty, !equipmentDrops.isEmpty {
                dropsStatusText = "Drop tables: \(relicDrops.count) relics (up to date)"
                return
            }
            let slimURL = dropsSlimURL
            let req = makeRequest(slimURL)
            let (slimData, _) = try await URLSession.shared.data(for: req)
            let both = await Task.detached(priority: .utility) {
                DropTableParser.parseAllDrops(slimData)
            }.value
            guard !both.relics.isEmpty else { return }
            relicDrops = both.relics
            equipmentDrops = both.equipment
            if let encoded = try? JSONEncoder().encode(both.relics) {
                try? encoded.write(to: parsedFile, options: .atomic)
            }
            if let eqEncoded = try? JSONEncoder().encode(both.equipment) {
                try? eqEncoded.write(to: equipParsedFile, options: .atomic)
            }
            if let remoteHash {
                try? remoteHash.write(to: hashFile, atomically: true, encoding: .utf8)
            }
            dropsStatusText = "Drop tables: \(both.relics.count) relics (updated)"
        } catch {
            if relicDrops.isEmpty {
                dropsStatusText = "Drop tables: couldn't download"
            }
        }
    }

    /// Loads localized item names from warframe.market `/v2/items` so non-English game screens
    /// match back to canonical English items and prices.
    func setLanguage(_ lang: GameLanguage) async {
        activeLanguage = lang
        if lang == .en {
            localizedAliases = [:]
            rebuildIndexes()
            return
        }
        let cacheFile = cacheDir.appendingPathComponent("wfm_i18n_\(lang.rawValue).json")
        if let data = try? Data(contentsOf: cacheFile),
           let cached = try? JSONDecoder().decode([String: String].self, from: data), !cached.isEmpty {
            localizedAliases = cached
            rebuildIndexes()
        }
        let url = URL(string: "https://api.warframe.market/v2/items")!
        let req = makeRequest(url, headers: ["Language": lang.rawValue, "Platform": "pc", "Accept": "application/json"])
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
        let aliases = await Task.detached(priority: .utility) { () -> [String: String] in
            guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let arr = root["data"] as? [[String: Any]] else { return [:] }
            var map: [String: String] = [:]
            for item in arr {
                guard let i18n = item["i18n"] as? [String: Any],
                      let enObj = i18n["en"] as? [String: Any],
                      let enName = enObj["name"] as? String,
                      let locObj = i18n[lang.rawValue] as? [String: Any],
                      let locName = locObj["name"] as? String,
                      locName != enName else { continue }
                map[locName] = enName
            }
            return map
        }.value
        guard !aliases.isEmpty else { return }
        localizedAliases = aliases
        if let enc = try? JSONEncoder().encode(aliases) {
            try? enc.write(to: cacheFile, options: .atomic)
        }
        rebuildIndexes()
    }

    /// Synchronous entry point for unit tests.
    func loadForTesting(prices pd: Data, filtered fd: Data, slimDrops: Data? = nil) {
        apply(prices: pd, filtered: fd, source: "test")
        if let slimDrops {
            let both = DropTableParser.parseAllDrops(slimDrops)
            relicDrops = both.relics
            equipmentDrops = both.equipment
        }
    }

    nonisolated static func canonical(_ n: String, _ type: String) -> String {
        if n.hasSuffix("Blueprint") { return n }
        if type == "Warframes", ["Neuroptics", "Chassis", "Systems"].contains(where: { n.hasSuffix($0) }) {
            return n + " Blueprint"
        }
        if type == "Archwing", ["Systems", "Harness", "Wings"].contains(where: { n.hasSuffix($0) }) {
            return n + " Blueprint"
        }
        return n
    }

    private func apply(prices pd: Data, filtered fd: Data, source: String) {
        guard let pArr = (try? JSONSerialization.jsonObject(with: pd)) as? [[String: Any]],
              let root = (try? JSONSerialization.jsonObject(with: fd)) as? [String: Any] else {
            statusText = "Prices: data format not recognised"
            return
        }

        var pm: [String: (plat: Double, vol: Int)] = [:]
        for e in pArr {
            guard let n = e["name"] as? String else { continue }
            let avg = num(e["custom_avg"]) ?? 0
            let vol = Int(num(e["today_vol"]) ?? 0) + Int(num(e["yesterday_vol"]) ?? 0)
            pm[n] = (avg, vol)
        }

        var its: [String: RewardItem] = [:]
        var partType: [String: String] = [:]
        var parsedSets: [PrimeSet] = []

        if let eq = root["eqmt"] as? [String: Any] {
            for (setName, sv) in eq {
                guard let so = sv as? [String: Any] else { continue }
                let type = so["type"] as? String ?? ""
                let setVaulted = so["vaulted"] as? Bool ?? false
                guard let parts = so["parts"] as? [String: Any] else { continue }
                var setParts: [PrimeSetPart] = []
                for (pn, pv) in parts {
                    let po = pv as? [String: Any] ?? [:]
                    partType[pn] = type
                    let cn = Self.canonical(pn, type)
                    let price = pm[cn] ?? pm[pn]
                    let duc = num(po["ducats"]).map { Int($0) }
                    let pVaulted = po["vaulted"] as? Bool ?? false
                    let reqCount = max(1, Int(num(po["count"]) ?? 1))
                    its[cn] = RewardItem(name: cn,
                                         plat: price?.plat,
                                         volume: price?.vol,
                                         ducats: duc,
                                         vaulted: pVaulted)
                    setParts.append(PrimeSetPart(name: cn, requiredCount: reqCount, ducats: duc, vaulted: pVaulted))
                }
                if setName.contains("Prime"), !setParts.isEmpty {
                    setParts.sort { $0.name < $1.name }
                    parsedSets.append(PrimeSet(id: setName, type: type, vaulted: setVaulted, parts: setParts))
                }
            }
        }
        parsedSets.sort { $0.id < $1.id }

        if let ign = root["ignored_items"] as? [String: Any] {
            for (n, _) in ign where its[n] == nil {
                let price = pm[n]
                its[n] = RewardItem(name: n, plat: price?.plat ?? 0, volume: price?.vol, ducats: nil, vaulted: false)
            }
        }

        var rel: [Relic] = []
        let slots: [(String, Rarity)] = [("rare1", .rare), ("uncommon1", .uncommon), ("uncommon2", .uncommon),
                                         ("common1", .common), ("common2", .common), ("common3", .common)]
        if let rs = root["relics"] as? [String: Any] {
            for (era, ev) in rs {
                guard let eo = ev as? [String: Any] else { continue }
                for (code, cv) in eo {
                    guard let co = cv as? [String: Any] else { continue }
                    var drops: [Drop] = []
                    for (key, rar) in slots {
                        guard let n = co[key] as? String else { continue }
                        let cn = Self.canonical(n, partType[n] ?? "")
                        if its[cn] == nil {
                            let price = pm[cn] ?? pm[n]
                            its[cn] = RewardItem(name: cn, plat: price?.plat, volume: price?.vol, ducats: nil, vaulted: false)
                        }
                        drops.append(Drop(rarity: rar, name: cn))
                    }
                    if !drops.isEmpty {
                        rel.append(Relic(id: "\(era) \(code)", vaulted: co["vaulted"] as? Bool ?? false, drops: drops))
                    }
                }
            }
        }
        rel.sort { $0.id.localizedStandardCompare($1.id) == .orderedAscending }

        priceMap = pm
        items = its
        relics = rel
        sets = parsedSets
        relicByID = Dictionary(uniqueKeysWithValues: rel.map { ($0.id, $0) })
        dropIndex = Self.buildDropIndex(rel)
        relicDataVersion += 1
        rebuildIndexes()

        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        statusText = "Prices: \(pm.count) items, \(rel.count) relics (\(source) \(f.string(from: Date())))"
    }

    private func rebuildIndexes() {
        var idx = items.keys.map { IndexEntry(norm: Matcher.norm($0), name: $0) }
        var fullNames = Set(items.keys).union(priceMap.keys)
        for s in sets { fullNames.insert(s.id) }
        var gridIdx = fullNames.map { IndexEntry(norm: Matcher.norm($0), name: $0) }
        var wordPool = Set(items.keys.flatMap { $0.split(separator: " ").map(String.init) })

        for (locName, enName) in localizedAliases {
            let n = Matcher.norm(locName)
            guard !n.isEmpty else { continue }
            if items[enName] != nil {
                idx.append(IndexEntry(norm: n, name: enName))
            }
            if fullNames.contains(enName) {
                gridIdx.append(IndexEntry(norm: n, name: enName))
            }
            for w in locName.split(separator: " ") { wordPool.insert(String(w)) }
        }

        matchIndex = idx
        fullGridIndex = gridIdx
        customWords = Array(wordPool)
    }

    // MARK: Queries

    func ev(_ r: Relic, _ ref: Refinement) -> Double {
        r.drops.reduce(0) { $0 + ref.chance($1.rarity) * (items[$1.name]?.plat ?? 0) }
    }

    func evDucats(_ r: Relic, _ ref: Refinement) -> Double {
        r.drops.reduce(0) { $0 + ref.chance($1.rarity) * Double(items[$1.name]?.ducats ?? 0) }
    }

    /// Expected value when everyone in the squad cracks the same relic and you take the best reward.
    func evShare(_ r: Relic, _ ref: Refinement, players: Int = 4) -> Double {
        let outcomes = r.drops
            .map { (v: items[$0.name]?.plat ?? 0, p: ref.chance($0.rarity)) }
            .sorted { $0.v < $1.v }
        return expectedBestOfSquad(outcomes: outcomes, players: players)
    }

    func evShareDucats(_ r: Relic, _ ref: Refinement, players: Int = 4) -> Double {
        let outcomes = r.drops
            .map { (v: Double(items[$0.name]?.ducats ?? 0), p: ref.chance($0.rarity)) }
            .sorted { $0.v < $1.v }
        return expectedBestOfSquad(outcomes: outcomes, players: players)
    }

    private func expectedBestOfSquad(outcomes: [(v: Double, p: Double)], players: Int) -> Double {
        RelicPlanner.expectedBest(outcomes, squad: players)
    }

    func relicPrice(_ r: Relic) -> Double? {
        priceMap["\(r.id) Relic"]?.plat
    }

    func bestDrop(_ r: Relic, mode: PickMode = .best) -> Drop? {
        if mode == .ducats {
            return r.drops.max {
                (items[$0.name]?.ducats ?? -1, items[$0.name]?.plat ?? -1)
                    < (items[$1.name]?.ducats ?? -1, items[$1.name]?.plat ?? -1)
            }
        }
        return r.drops.max { (items[$0.name]?.plat ?? -1) < (items[$1.name]?.plat ?? -1) }
    }

    /// Picks the best reward card on a fissure reward screen for the chosen mode.
    static func bestRewardID(matches: [RewardMatch], mode: PickMode) -> UUID? {
        if mode == .ducats {
            return matches.max { a, b in
                (a.item.ducats ?? -1, a.item.plat ?? -1) < (b.item.ducats ?? -1, b.item.plat ?? -1)
            }?.id
        }
        return matches.max { a, b in
            (a.item.plat ?? -1, a.item.ducats ?? 0) < (b.item.plat ?? -1, b.item.ducats ?? 0)
        }?.id
    }

    /// Relics that drop a given canonical reward name, unvaulted first.
    func relicsDropping(_ itemName: String) -> [(relic: Relic, rarity: Rarity)] {
        dropIndex[itemName] ?? []
    }

    /// Item name → relics that drop it (unvaulted first, then by ID). Built once per data load because
    /// Missing Primes and the Mastery helper look up every part of every set on each refresh.
    nonisolated static func buildDropIndex(_ relics: [Relic]) -> [String: [(relic: Relic, rarity: Rarity)]] {
        var out: [String: [(relic: Relic, rarity: Rarity)]] = [:]
        for r in relics {
            var seen = Set<String>()
            for d in r.drops where seen.insert(d.name).inserted {
                out[d.name, default: []].append((r, d.rarity))
            }
        }
        for key in out.keys {
            out[key]?.sort {
                if $0.relic.vaulted != $1.relic.vaulted { return !$0.relic.vaulted }
                return $0.relic.id < $1.relic.id
            }
        }
        return out
    }

    func farmLocations(for relicID: String) -> [FarmSource] {
        relicDrops[relicID] ?? []
    }

    /// What cracking this relic costs you: the higher of its average drop value and what
    /// the relic itself sells for.
    func relicValue(_ r: Relic, _ ref: Refinement?) -> Double {
        max(ev(r, ref ?? .intact), relicPrice(r) ?? 0)
    }

    /// Splits the relics found on screen into the grid (labelled and ranked) and the one
    /// currently selected in the game's side panel (shown as a detail card).
    func layout(hits: [RelicHit], mode: PickMode, protectVaulted: Bool) -> (grid: [RelicSpot], selected: RelicDetailInfo?) {
        let leftHits = hits.filter { $0.rect.midX < 0.62 }
        let rightHits = hits.filter { $0.rect.midX >= 0.62 }
        let gridHits = leftHits.count >= 2 ? leftHits : hits
        let selectedHit = leftHits.count >= 2 ? rightHits.first : nil

        var platValues: [String: Double] = [:]
        var ducatValues: [String: Double] = [:]
        for h in gridHits {
            guard let r = relicByID[h.relicID] else { continue }
            platValues[h.relicID] = relicValue(r, h.refinement)
            ducatValues[h.relicID] = evDucats(r, h.refinement ?? .intact)
        }

        let ascendingPlat = platValues.keys.sorted { (platValues[$0] ?? 0) < (platValues[$1] ?? 0) }
        let ordered: [String]
        switch mode {
        case .cheap:
            ordered = ascendingPlat
        case .best:
            ordered = Array(ascendingPlat.reversed())
        case .ducats:
            ordered = ducatValues.keys.sorted { a, b in
                let da = ducatValues[a] ?? 0, db = ducatValues[b] ?? 0
                if abs(da - db) > 0.01 { return da > db }
                return (platValues[a] ?? 0) < (platValues[b] ?? 0)
            }
        }

        var candidates = ordered
        if (mode == .cheap || mode == .ducats) && protectVaulted {
            let open = ordered.filter { !(relicByID[$0]?.vaulted ?? false) }
            if !open.isEmpty { candidates = open + ordered.filter { relicByID[$0]?.vaulted ?? false } }
        }
        var rank: [String: Int] = [:]
        for (i, id) in candidates.enumerated() { rank[id] = i + 1 }
        var tier: [String: Int] = [:]
        let n = max(ascendingPlat.count - 1, 1)
        for (i, id) in ascendingPlat.enumerated() {
            let f = Double(i) / Double(n)
            tier[id] = ascendingPlat.count < 3 ? (i == 0 ? 0 : 2) : (f < 0.34 ? 0 : (f < 0.67 ? 1 : 2))
        }

        let grid: [RelicSpot] = gridHits.compactMap { h in
            guard let r = relicByID[h.relicID] else { return nil }
            let best = bestDrop(r, mode: mode)
            let rk = rank[h.relicID] ?? 99
            return RelicSpot(name: r.id,
                             vaulted: r.vaulted,
                             bestName: best?.name ?? "–",
                             bestPlat: best.flatMap { items[$0.name]?.plat },
                             bestRarity: best?.rarity ?? .common,
                             bestChanceIntact: best.map { Refinement.intact.chance($0.rarity) } ?? 0,
                             bestChanceRadiant: best.map { Refinement.radiant.chance($0.rarity) } ?? 0,
                             refinement: h.refinement,
                             value: platValues[h.relicID] ?? 0,
                             ducatValue: ducatValues[h.relicID] ?? 0,
                             mode: mode,
                             rank: rk,
                             isPick: rk == 1,
                             tier: tier[h.relicID] ?? 1,
                             rect: h.rect)
        }

        var detail: RelicDetailInfo?
        if let s = selectedHit, let r = relicByID[s.relicID] {
            let rows = r.drops
                .map { d in
                    DetailRow(rarity: d.rarity, name: d.name, plat: items[d.name]?.plat, ducats: items[d.name]?.ducats,
                              chances: Refinement.allCases.map { $0.chance(d.rarity) })
                }
                .sorted {
                    if mode == .ducats {
                        return ($0.ducats ?? -1, $0.plat ?? -1) > ($1.ducats ?? -1, $1.plat ?? -1)
                    }
                    return ($0.plat ?? -1) > ($1.plat ?? -1)
                }
            let v = relicValue(r, s.refinement)
            let verdict: String
            if let rk = rank[r.id], !gridHits.isEmpty {
                if rk == 1 {
                    switch mode {
                    case .cheap: verdict = "✓ Cheapest relic on screen: good one to burn"
                    case .best: verdict = "✓ Best relic on screen to crack"
                    case .ducats: verdict = "✓ Highest ducats per crack on screen"
                    }
                } else {
                    verdict = "#\(rk) of \(rank.count) on screen for \(mode.short.lowercased())"
                }
            } else if v < 3 {
                verdict = "Cheap to run"
            } else if v < 10 {
                verdict = "Medium value"
            } else {
                verdict = "Valuable: consider selling it or radsharing"
            }
            detail = RelicDetailInfo(name: r.id,
                                     vaulted: r.vaulted,
                                     refinement: s.refinement,
                                     rows: rows,
                                     evs: Refinement.allCases.map { ev(r, $0) },
                                     ducatEvs: Refinement.allCases.map { evDucats(r, $0) },
                                     evShare: evShare(r, .radiant),
                                     relicPlat: relicPrice(r),
                                     farmSources: Array(farmLocations(for: r.id).prefix(3)),
                                     verdict: verdict,
                                     rect: s.rect)
        }
        return (grid, detail)
    }

    func searchPrices(_ query: String) -> [PriceRow] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        var names = Set(priceMap.keys)
        for k in items.keys { names.insert(k) }
        let rows: [PriceRow] = names.compactMap { n in
            let l = n.lowercased()
            if !words.allSatisfy({ l.contains($0) }) { return nil }
            let p = priceMap[n]
            return PriceRow(name: n, plat: p?.plat ?? items[n]?.plat, volume: p?.vol ?? items[n]?.volume, ducats: items[n]?.ducats)
        }
        let sorted = rows.sorted { ($0.plat ?? -1) > ($1.plat ?? -1) }
        return Array(sorted.prefix(words.isEmpty ? 150 : 400))
    }
}
