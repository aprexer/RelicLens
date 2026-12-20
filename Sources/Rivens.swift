// Riven weapon/attribute catalogues, stat roll grading, reroll comparison,
// live warframe.market auction pricing, and Riven Sniper notifications.

import Foundation

// MARK: - Models

struct RivenAuctionStat: Hashable, Sendable {
    let slug: String
    let value: Double
    let positive: Bool
}

struct RivenAuction: Identifiable, Hashable, Sendable {
    let id: String
    let weaponSlug: String
    let rivenName: String
    let buyoutPrice: Int?
    let startingPrice: Int
    let masteryLevel: Int
    let modRank: Int
    let rerolls: Int
    let attributes: [RivenAuctionStat]
    let sellerName: String
    let sellerStatus: String    // "ingame", "online", "offline"
    let similarityScore: Double // 0–1 overlap against target riven stats

    func whisperText(weaponName: String) -> String {
        let price = buyoutPrice ?? startingPrice
        let title = rivenName.isEmpty ? weaponName : "\(weaponName) \(rivenName)"
        return "/w \(sellerName) Hi! I want to buy: \"\(title)\" Riven for \(price) platinum. (warframe.market)"
    }
}

struct GradedRivenStat: Identifiable, Equatable, Sendable {
    var id: String { "\(attributeSlug ?? rawText)-\(value)" }
    let rawText: String
    let attributeName: String
    let attributeSlug: String?
    let value: Double
    let isNegative: Bool
    let tierLetter: String      // "S", "A", "B", "C", "D"
    let desirabilityNote: String
}

struct RivenGradeReport: Equatable, Sendable {
    let weaponName: String
    let weaponSlug: String
    let disposition: Double
    let overallGrade: String    // "S", "A", "B", "C", "D"
    let overallScore: Double    // 0–100
    let summary: String
    let gradedStats: [GradedRivenStat]
}

struct RivenValuation: Sendable {
    let floorBuyout: Int?       // cheapest unrolled/trash buyout on this weapon
    let similarMedianPlat: Int? // median buyout of auctions sharing >= 2 positive stats
    let similarRange: (low: Int, high: Int)?
    let closestAuctions: [RivenAuction]
}

struct RivenWatch: Codable, Identifiable, Equatable, Sendable {
    static let maxRememberedAuctions = 250

    var id = UUID()
    var weaponSlug: String
    var weaponName: String
    var requiredPositives: [String] // attribute slugs
    var requireNegative: Bool
    var maxBuyoutPlat: Int
    var enabled: Bool = true
    var seenAuctionIDs: Set<String> = []
    var seenAuctionOrder: [String] = []
    var lastMatchSummary: String?

    init(id: UUID = UUID(), weaponSlug: String, weaponName: String, requiredPositives: [String],
         requireNegative: Bool, maxBuyoutPlat: Int, enabled: Bool = true,
         seenAuctionIDs: Set<String> = [], seenAuctionOrder: [String] = [], lastMatchSummary: String? = nil) {
        self.id = id
        self.weaponSlug = weaponSlug
        self.weaponName = weaponName
        self.requiredPositives = requiredPositives
        self.requireNegative = requireNegative
        self.maxBuyoutPlat = maxBuyoutPlat
        self.enabled = enabled
        self.seenAuctionIDs = seenAuctionIDs
        self.seenAuctionOrder = seenAuctionOrder.isEmpty ? Array(seenAuctionIDs) : seenAuctionOrder
        self.lastMatchSummary = lastMatchSummary
    }

    private enum CodingKeys: String, CodingKey {
        case id, weaponSlug, weaponName, requiredPositives, requireNegative, maxBuyoutPlat
        case enabled, seenAuctionIDs, seenAuctionOrder, lastMatchSummary
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        weaponSlug = try c.decode(String.self, forKey: .weaponSlug)
        weaponName = try c.decode(String.self, forKey: .weaponName)
        requiredPositives = try c.decode([String].self, forKey: .requiredPositives)
        requireNegative = try c.decode(Bool.self, forKey: .requireNegative)
        maxBuyoutPlat = try c.decode(Int.self, forKey: .maxBuyoutPlat)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        let set = try c.decodeIfPresent(Set<String>.self, forKey: .seenAuctionIDs) ?? []
        let order = try c.decodeIfPresent([String].self, forKey: .seenAuctionOrder) ?? Array(set)
        seenAuctionOrder = order
        seenAuctionIDs = set.isEmpty ? Set(order) : set
        lastMatchSummary = try c.decodeIfPresent(String.self, forKey: .lastMatchSummary)
    }

    /// Records an auction ID as seen and evicts the oldest IDs in FIFO order once above `limit`,
    /// so sellers who briefly go offline aren't forgotten and re-notified.
    mutating func rememberAuction(_ auctionID: String, limit: Int = Self.maxRememberedAuctions) -> Bool {
        guard !seenAuctionIDs.contains(auctionID) else { return false }
        seenAuctionIDs.insert(auctionID)
        seenAuctionOrder.append(auctionID)
        if seenAuctionOrder.count > limit {
            let overflow = seenAuctionOrder.count - limit
            let evicted = seenAuctionOrder.prefix(overflow)
            for old in evicted { seenAuctionIDs.remove(old) }
            seenAuctionOrder.removeFirst(overflow)
        }
        return true
    }
}

// MARK: - Grader & Parser

enum RivenGrader {
    private static let topPositives: Set<String> = [
        "critical_damage", "critical_chance", "multishot", "base_damage_/_melee_damage",
        "fire_rate_/_attack_speed", "toxin_damage", "heat_damage", "cold_damage", "electric_damage",
        "status_chance", "range", "initial_combo"
    ]
    private static let decentPositives: Set<String> = [
        "magazine_capacity", "reload_speed", "punch_through", "projectile_speed",
        "combo_duration", "slash_damage", "critical_chance_on_slide_attack"
    ]
    private static let harmlessNegatives: Set<String> = [
        "zoom", "recoil", "ammo_maximum", "impact_damage", "puncture_damage",
        "finisher_damage", "Critical_chance_on_slide_attack".lowercased(),
        "damage_vs_infested", "damage_vs_corpus", "projectile_speed"
    ]
    private static let cripplingNegatives: Set<String> = [
        "critical_damage", "critical_chance", "multishot", "base_damage_/_melee_damage",
        "fire_rate_/_attack_speed", "status_chance", "range", "damage_vs_grineer"
    ]

    /// Base rifle/average 1.0-disposition values for roll-percentage estimation when known.
    private static let baseAtDispoOne: [String: Double] = [
        "critical_chance": 150.0, "critical_damage": 120.0, "multishot": 90.0,
        "base_damage_/_melee_damage": 165.0, "fire_rate_/_attack_speed": 60.0,
        "toxin_damage": 90.0, "heat_damage": 90.0, "cold_damage": 90.0, "electric_damage": 90.0,
        "status_chance": 90.0, "reload_speed": 50.0, "magazine_capacity": 50.0,
        "zoom": 60.0, "recoil": 90.0, "range": 1.9, "punch_through": 2.7, "combo_duration": 8.0
    ]

    static func grade(card: ParsedRivenCard, weapon: RivenWeaponRef?, attributes: [RivenAttrRef]) -> RivenGradeReport {
        let dispo = weapon?.disposition ?? 1.0
        let attrBySlug = Dictionary(uniqueKeysWithValues: attributes.map { ($0.slug, $0) })

        let posStats = card.stats.filter { !$0.isNegative }
        let negStats = card.stats.filter { $0.isNegative }
        let hasCurse = !negStats.isEmpty
        let configMult: Double = {
            switch (posStats.count, hasCurse) {
            case (2, false): return 0.99
            case (2, true):  return 1.2375
            case (3, false): return 0.75
            default:         return 0.9375
            }
        }()

        var score = 0.0
        var graded: [GradedRivenStat] = []

        for st in card.stats {
            let slug = st.attributeSlug ?? ""
            let attrName = attrBySlug[slug]?.name ?? st.rawText
            if !st.isNegative {
                let statWeight: Double
                let note: String
                if topPositives.contains(slug) {
                    statWeight = 28.0
                    note = "High-demand stat"
                } else if decentPositives.contains(slug) {
                    statWeight = 16.0
                    note = "Useful utility stat"
                } else {
                    statWeight = 8.0
                    note = "Niche stat"
                }
                // Roll quality bonus (-10% to +10% around expected value) when base is known.
                var rollLetter = statWeight >= 25 ? "A" : (statWeight >= 15 ? "B" : "C")
                var rollBonus = 1.0
                if let base = baseAtDispoOne[slug], base > 0 {
                    let expected = base * dispo * configMult
                    let ratio = abs(st.value) / max(0.01, expected)
                    if ratio >= 1.05 { rollLetter = "S"; rollBonus = 1.12 }
                    else if ratio >= 0.98 { rollLetter = statWeight >= 25 ? "A" : "B"; rollBonus = 1.02 }
                    else if ratio < 0.93 { rollLetter = "C"; rollBonus = 0.90 }
                }
                score += statWeight * rollBonus
                graded.append(GradedRivenStat(rawText: st.rawText, attributeName: attrName, attributeSlug: st.attributeSlug,
                                              value: st.value, isNegative: false, tierLetter: rollLetter, desirabilityNote: note))
            } else {
                if harmlessNegatives.contains(slug) {
                    score += 18.0
                    graded.append(GradedRivenStat(rawText: st.rawText, attributeName: attrName, attributeSlug: st.attributeSlug,
                                                  value: st.value, isNegative: true, tierLetter: "S",
                                                  desirabilityNote: "Harmless negative (+25% boost to positives)"))
                } else if cripplingNegatives.contains(slug) {
                    score -= 28.0
                    graded.append(GradedRivenStat(rawText: st.rawText, attributeName: attrName, attributeSlug: st.attributeSlug,
                                                  value: st.value, isNegative: true, tierLetter: "D",
                                                  desirabilityNote: "Harmful negative (hurts DPS)"))
                } else {
                    score += 4.0
                    graded.append(GradedRivenStat(rawText: st.rawText, attributeName: attrName, attributeSlug: st.attributeSlug,
                                                  value: st.value, isNegative: true, tierLetter: "B",
                                                  desirabilityNote: "Manageable negative"))
                }
            }
        }

        let clamped = min(100.0, max(0.0, score))
        let letter: String
        let summary: String
        if clamped >= 84 {
            letter = "S"; summary = "God-tier / top meta roll"
        } else if clamped >= 65 {
            letter = "A"; summary = "Strong sellable roll"
        } else if clamped >= 45 {
            letter = "B"; summary = "Usable personal roll"
        } else if clamped >= 25 {
            letter = "C"; summary = "Below average — consider rerolling"
        } else {
            letter = "D"; summary = "Unrolled / trash value — reroll"
        }

        return RivenGradeReport(weaponName: card.weaponName,
                                weaponSlug: card.weaponSlug,
                                disposition: dispo,
                                overallGrade: letter,
                                overallScore: clamped,
                                summary: summary,
                                gradedStats: graded)
    }

    static func compareReroll(current: RivenGradeReport, candidate: RivenGradeReport) -> String {
        let diff = candidate.overallScore - current.overallScore
        if diff >= 6 {
            return "Recommended: Take NEW roll (\(candidate.overallGrade), +\(Int(diff.rounded())) pts)"
        } else if diff <= -6 {
            return "Recommended: Keep CURRENT roll (\(current.overallGrade), +\(Int((-diff).rounded())) pts)"
        }
        return "Close tie (\(current.overallGrade) vs \(candidate.overallGrade)) — pick whichever fits your build"
    }

    /// Parses warframe.market `/v1/auctions/search?type=riven` JSON and computes similarity
    /// against `targetPositives` and `targetHasNegative`.
    static func parseAndScoreAuctions(_ data: Data, weaponSlug: String,
                                      targetPositives: Set<String>, targetHasNegative: Bool) -> RivenValuation {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let payload = root["payload"] as? [String: Any],
              let arr = payload["auctions"] as? [[String: Any]] else {
            return RivenValuation(floorBuyout: nil, similarMedianPlat: nil, similarRange: nil, closestAuctions: [])
        }

        var auctions: [RivenAuction] = []
        for a in arr {
            guard (a["closed"] as? Bool) != true,
                  (a["visible"] as? Bool ?? true) == true,
                  let id = a["id"] as? String,
                  let item = a["item"] as? [String: Any] else { continue }

            let buyout = intVal(a["buyout_price"])
            let start = intVal(a["starting_price"]) ?? buyout ?? 0
            let owner = (a["owner"] as? [String: Any]) ?? [:]
            let status = (owner["status"] as? String) ?? "offline"
            let seller = (owner["ingame_name"] as? String) ?? "Unknown"

            let rawAttrs = (item["attributes"] as? [[String: Any]]) ?? []
            var stats: [RivenAuctionStat] = []
            var auctionPos = Set<String>()
            var auctionHasNeg = false
            for ra in rawAttrs {
                guard let slug = ra["url_name"] as? String else { continue }
                let val = doubleVal(ra["value"]) ?? 0
                let pos = (ra["positive"] as? Bool) ?? (val >= 0)
                stats.append(RivenAuctionStat(slug: slug, value: val, positive: pos))
                if pos { auctionPos.insert(slug) } else { auctionHasNeg = true }
            }

            let overlap: Double
            if targetPositives.isEmpty {
                overlap = 0.5
            } else {
                let shared = Double(targetPositives.intersection(auctionPos).count)
                let baseSim = shared / Double(max(targetPositives.count, auctionPos.count))
                let negBonus = (targetHasNegative && auctionHasNeg) ? 0.12 : 0.0
                overlap = min(1.0, baseSim + negBonus)
            }

            auctions.append(RivenAuction(id: id,
                                         weaponSlug: (item["weapon_url_name"] as? String) ?? weaponSlug,
                                         rivenName: (item["name"] as? String) ?? "",
                                         buyoutPrice: buyout,
                                         startingPrice: start,
                                         masteryLevel: intVal(item["mastery_level"]) ?? 8,
                                         modRank: intVal(item["mod_rank"]) ?? 0,
                                         rerolls: intVal(item["re_rolls"]) ?? 0,
                                         attributes: stats,
                                         sellerName: seller,
                                         sellerStatus: status,
                                         similarityScore: overlap))
        }

        // Prefer online/in-game buyouts for floor & valuation when enough exist.
        let activeBuyouts = auctions.filter { $0.buyoutPrice != nil && ($0.sellerStatus == "ingame" || $0.sellerStatus == "online") }
        let pool = activeBuyouts.count >= 3 ? activeBuyouts : auctions.filter { $0.buyoutPrice != nil }
        let floor = pool.compactMap(\.buyoutPrice).min()

        let similar = pool
            .filter { a in
                guard !targetPositives.isEmpty else { return false }
                let aPos = Set(a.attributes.filter(\.positive).map(\.slug))
                let need = min(2, targetPositives.count)
                return targetPositives.intersection(aPos).count >= need
            }
            .sorted { ($0.similarityScore, -($0.buyoutPrice ?? 999_999)) > ($1.similarityScore, -($1.buyoutPrice ?? 999_999)) }

        let simPrices = similar.compactMap(\.buyoutPrice).sorted()
        let median: Int? = simPrices.isEmpty ? nil : simPrices[simPrices.count / 2]
        let range: (Int, Int)? = simPrices.isEmpty ? nil : (simPrices.first!, simPrices.last!)

        let closest = (similar.isEmpty ? pool : similar)
            .sorted {
                if abs($0.similarityScore - $1.similarityScore) > 0.05 { return $0.similarityScore > $1.similarityScore }
                return ($0.buyoutPrice ?? 999_999) < ($1.buyoutPrice ?? 999_999)
            }

        return RivenValuation(floorBuyout: floor,
                              similarMedianPlat: median,
                              similarRange: range,
                              closestAuctions: Array(closest.prefix(8)))
    }

    private static func intVal(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(d) }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) }
        return nil
    }

    private static func doubleVal(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }
}

// MARK: - Riven Store & Sniper

@MainActor
final class RivenStore: ObservableObject {
    static let shared = RivenStore()

    @Published private(set) var weapons: [RivenWeaponRef] = []
    @Published private(set) var attributes: [RivenAttrRef] = []
    @Published private(set) var watches: [RivenWatch] = []
    @Published private(set) var lastScan: RivenScanResult?
    @Published private(set) var lastPrimaryGrade: RivenGradeReport?
    @Published private(set) var lastCandidateGrade: RivenGradeReport?
    @Published private(set) var lastValuation: RivenValuation?
    @Published private(set) var statusText = "Riven data: not loaded yet"

    private let dir: URL
    private var sniperTimer: Timer?

    init(directory: URL? = nil) {
        self.dir = directory ?? DataStore.appSupportDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        loadCached()
    }

    func start() {
        Task { await refreshCataloguesIfNeeded() }
        scheduleSniper()
    }

    func refreshCataloguesIfNeeded(force: Bool = false) async {
        if !force && !weapons.isEmpty && !attributes.isEmpty { return }
        let wFile = dir.appendingPathComponent("riven_weapons.json")
        let aFile = dir.appendingPathComponent("riven_attributes.json")
        do {
            await MarketRateLimiter.shared.acquire()
            var wReq = URLRequest(url: URL(string: "https://api.warframe.market/v2/riven/weapons")!)
            wReq.setValue(DataStore.userAgent, forHTTPHeaderField: "User-Agent")
            wReq.setValue("en", forHTTPHeaderField: "Language")
            let (wd, _) = try await URLSession.shared.data(for: wReq)

            await MarketRateLimiter.shared.acquire()
            var aReq = URLRequest(url: URL(string: "https://api.warframe.market/v2/riven/attributes")!)
            aReq.setValue(DataStore.userAgent, forHTTPHeaderField: "User-Agent")
            aReq.setValue("en", forHTTPHeaderField: "Language")
            let (ad, _) = try await URLSession.shared.data(for: aReq)

            try? wd.write(to: wFile, options: .atomic)
            try? ad.write(to: aFile, options: .atomic)
            applyCatalogues(weaponsData: wd, attrsData: ad)
        } catch {
            if weapons.isEmpty {
                statusText = "Riven data: couldn't download (\(error.localizedDescription))"
            }
        }
    }

    func evaluateScanned(_ scan: RivenScanResult) async {
        lastScan = scan
        let w = weapons.first { $0.slug == scan.primary.weaponSlug }
        lastPrimaryGrade = RivenGrader.grade(card: scan.primary, weapon: w, attributes: attributes)
        if let cand = scan.rerollCandidate {
            lastCandidateGrade = RivenGrader.grade(card: cand, weapon: w, attributes: attributes)
        } else {
            lastCandidateGrade = nil
        }
        let targetCard = scan.rerollCandidate ?? scan.primary
        let posSlugs = Set(targetCard.stats.filter { !$0.isNegative }.compactMap(\.attributeSlug))
        let hasNeg = targetCard.stats.contains(where: \.isNegative)
        lastValuation = try? await searchAuctions(weaponSlug: targetCard.weaponSlug,
                                                  positiveSlugs: posSlugs,
                                                  hasNegative: hasNeg)
    }

    func searchAuctions(weaponSlug: String, positiveSlugs: Set<String>, hasNegative: Bool) async throws -> RivenValuation {
        await MarketRateLimiter.shared.acquire()
        var comps = URLComponents(string: "https://api.warframe.market/v1/auctions/search")!
        var items = [
            URLQueryItem(name: "type", value: "riven"),
            URLQueryItem(name: "weapon_url_name", value: weaponSlug),
            URLQueryItem(name: "buyout_policy", value: "direct"),
            URLQueryItem(name: "sort_by", value: "price_asc")
        ]
        if !positiveSlugs.isEmpty {
            items.append(URLQueryItem(name: "positive_stats", value: positiveSlugs.sorted().joined(separator: ",")))
        }
        comps.queryItems = items
        var req = URLRequest(url: comps.url!)
        req.setValue(DataStore.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("pc", forHTTPHeaderField: "Platform")
        req.timeoutInterval = 25
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        await MarketRateLimiter.shared.recordStatus(code, retryAfterHeader: (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After"))
        guard (200..<300).contains(code) else {
            throw MarketError("warframe.market riven search returned HTTP \(code).")
        }
        return RivenGrader.parseAndScoreAuctions(data, weaponSlug: weaponSlug,
                                                 targetPositives: positiveSlugs,
                                                 targetHasNegative: hasNegative)
    }

    // MARK: Sniper Watches

    func addWatch(weaponSlug: String, weaponName: String, positives: [String], requireNegative: Bool, maxPlat: Int) {
        let wasEmpty = watches.isEmpty
        let w = RivenWatch(weaponSlug: weaponSlug,
                           weaponName: weaponName,
                           requiredPositives: positives,
                           requireNegative: requireNegative,
                           maxBuyoutPlat: max(1, maxPlat))
        watches.insert(w, at: 0)
        saveWatches()
        if wasEmpty {
            MacNotifier.requestPermissionIfNeeded()
        }
        Task { await pollWatchesOnce() }
    }

    func toggleWatch(id: UUID) {
        guard let i = watches.firstIndex(where: { $0.id == id }) else { return }
        watches[i].enabled.toggle()
        saveWatches()
    }

    func removeWatch(id: UUID) {
        watches.removeAll { $0.id == id }
        saveWatches()
    }

    private func scheduleSniper() {
        sniperTimer?.invalidate()
        sniperTimer = Timer.scheduledTimer(withTimeInterval: 180, repeats: true) { _ in
            Task { @MainActor in await RivenStore.shared.pollWatchesOnce() }
        }
    }

    func pollWatchesOnce() async {
        guard watches.contains(where: \.enabled) else { return }
        var changed = false
        for i in watches.indices where watches[i].enabled {
            let w = watches[i]
            let posSet = Set(w.requiredPositives)
            guard let val = try? await searchAuctions(weaponSlug: w.weaponSlug,
                                                      positiveSlugs: posSet,
                                                      hasNegative: w.requireNegative) else { continue }
            for a in val.closestAuctions {
                guard let buyout = a.buyoutPrice, buyout <= w.maxBuyoutPlat else { continue }
                guard a.sellerStatus == "ingame" || a.sellerStatus == "online" else { continue }
                let aPos = Set(a.attributes.filter(\.positive).map(\.slug))
                guard posSet.isSubset(of: aPos) else { continue }
                if w.requireNegative && !a.attributes.contains(where: { !$0.positive }) { continue }
                if watches[i].rememberAuction(a.id) {
                    let summary = "\(w.weaponName) \(a.rivenName) — \(buyout)p (\(a.sellerName))"
                    watches[i].lastMatchSummary = summary
                    changed = true
                    MacNotifier.post(id: "riven-\(a.id)",
                                     title: "Riven Sniper Match (\(buyout)p)",
                                     body: "\(summary). Open RelicLens Rivens tab to copy /w.")
                }
            }
        }
        if changed { saveWatches() }
    }

    // MARK: Persistence

    private func loadCached() {
        let wFile = dir.appendingPathComponent("riven_weapons.json")
        let aFile = dir.appendingPathComponent("riven_attributes.json")
        if let wd = try? Data(contentsOf: wFile), let ad = try? Data(contentsOf: aFile) {
            applyCatalogues(weaponsData: wd, attrsData: ad)
        }
        let watchFile = dir.appendingPathComponent("riven_watches.json")
        if let d = try? Data(contentsOf: watchFile),
           let dec = try? JSONDecoder().decode([RivenWatch].self, from: d) {
            watches = dec
        }
    }

    private func saveWatches() {
        let watchFile = dir.appendingPathComponent("riven_watches.json")
        if let d = try? JSONEncoder().encode(watches) {
            try? d.write(to: watchFile, options: .atomic)
        }
    }

    func applyCatalogues(weaponsData wd: Data, attrsData ad: Data) {
        if let wRoot = (try? JSONSerialization.jsonObject(with: wd)) as? [String: Any],
           let wArr = wRoot["data"] as? [[String: Any]] {
            weapons = wArr.compactMap { o in
                guard let slug = o["slug"] as? String else { return nil }
                let en = ((o["i18n"] as? [String: Any])?["en"] as? [String: Any])?["name"] as? String ?? slug
                let disp = (o["disposition"] as? Double) ?? ((o["disposition"] as? NSNumber)?.doubleValue ?? 1.0)
                let rType = (o["rivenType"] as? String) ?? "rifle"
                return RivenWeaponRef(name: en, slug: slug, disposition: disp, rivenType: rType)
            }.sorted { $0.name < $1.name }
        }
        if let aRoot = (try? JSONSerialization.jsonObject(with: ad)) as? [String: Any],
           let aArr = aRoot["data"] as? [[String: Any]] {
            attributes = aArr.compactMap { o in
                guard let slug = o["slug"] as? String else { return nil }
                let en = ((o["i18n"] as? [String: Any])?["en"] as? [String: Any])?["name"] as? String ?? slug
                return RivenAttrRef(name: en,
                                    slug: slug,
                                    prefix: (o["prefix"] as? String) ?? "",
                                    suffix: (o["suffix"] as? String) ?? "",
                                    positiveIsNegative: (o["positiveIsNegative"] as? Bool) ?? false)
            }.sorted { $0.name < $1.name }
        }
        statusText = "Riven data: \(weapons.count) weapons, \(attributes.count) stats"
    }
}
