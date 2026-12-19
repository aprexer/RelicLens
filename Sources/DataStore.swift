import Foundation
import SwiftUI

// MARK: - Models

enum Rarity: String, Hashable {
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

enum Refinement: String, CaseIterable, Identifiable {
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

struct Drop: Hashable {
    let rarity: Rarity
    let name: String
}

struct Relic: Identifiable {
    let id: String          // e.g. "Axi A1"
    let vaulted: Bool
    let drops: [Drop]
}

struct IndexEntry: Sendable {
    let norm: [UInt8]
    let name: String
}

struct PriceRow: Identifiable {
    var id: String { name }
    let name: String
    let plat: Double?
    let volume: Int?
    let ducats: Int?

    var marketURL: URL {
        let slug = name.lowercased()
            .replacingOccurrences(of: "&", with: "and")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        return URL(string: "https://warframe.market/items/\(slug)") ?? URL(string: "https://warframe.market")!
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

// MARK: - Store

/// Loads WFInfo's public data feeds (hosted by Warframe Community Developers):
///  - prices: warframe.market averages + 48h volume, refreshed every ~2 hours
///  - filtered_items: every relic's contents, ducat values and vaulted status
@MainActor
final class DataStore: ObservableObject {
    static let shared = DataStore()

    @Published private(set) var items: [String: RewardItem] = [:]
    @Published private(set) var relics: [Relic] = []
    @Published private(set) var relicByID: [String: Relic] = [:]
    @Published private(set) var statusText = "Prices: loading…"

    private(set) var priceMap: [String: (plat: Double, vol: Int)] = [:]
    private(set) var matchIndex: [IndexEntry] = []
    private(set) var customWords: [String] = []

    private let pricesURL = URL(string: "https://api.warframestat.us/wfinfo/prices")!
    private let itemsURL = URL(string: "https://api.warframestat.us/wfinfo/filtered_items")!
    private var refreshTimer: Timer?

    private var cacheDir: URL {
        let d = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/RelicLens")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func start() {
        let p = cacheDir.appendingPathComponent("prices.json")
        let f = cacheDir.appendingPathComponent("filtered_items.json")
        if let pd = try? Data(contentsOf: p), let fd = try? Data(contentsOf: f) {
            apply(prices: pd, filtered: fd, source: "cached")
        }
        Task { await refresh() }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2 * 3600, repeats: true) { _ in
            Task { @MainActor in await DataStore.shared.refresh() }
        }
    }

    func refresh() async {
        let pu = pricesURL
        let iu = itemsURL
        do {
            async let p = URLSession.shared.data(from: pu)
            async let f = URLSession.shared.data(from: iu)
            let (pd, _) = try await p
            let (fd, _) = try await f
            try? pd.write(to: cacheDir.appendingPathComponent("prices.json"))
            try? fd.write(to: cacheDir.appendingPathComponent("filtered_items.json"))
            apply(prices: pd, filtered: fd, source: "updated")
        } catch {
            if items.isEmpty {
                statusText = "Prices: couldn't download (\(error.localizedDescription))"
            } else if !statusText.hasSuffix("(refresh failed)") {
                statusText += " (refresh failed)"
            }
        }
    }

    static func canonical(_ n: String, _ type: String) -> String {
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

        if let eq = root["eqmt"] as? [String: Any] {
            for (_, sv) in eq {
                guard let so = sv as? [String: Any] else { continue }
                let type = so["type"] as? String ?? ""
                guard let parts = so["parts"] as? [String: Any] else { continue }
                for (pn, pv) in parts {
                    let po = pv as? [String: Any] ?? [:]
                    partType[pn] = type
                    let cn = Self.canonical(pn, type)
                    let price = pm[cn] ?? pm[pn]
                    its[cn] = RewardItem(name: cn,
                                         plat: price?.plat,
                                         volume: price?.vol,
                                         ducats: num(po["ducats"]).map { Int($0) },
                                         vaulted: po["vaulted"] as? Bool ?? false)
                }
            }
        }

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
        relicByID = Dictionary(uniqueKeysWithValues: rel.map { ($0.id, $0) })
        matchIndex = its.keys.map { IndexEntry(norm: Matcher.norm($0), name: $0) }
        customWords = Array(Set(its.keys.flatMap { $0.split(separator: " ").map(String.init) }))

        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        statusText = "Prices: \(pm.count) items, \(rel.count) relics (\(source) \(f.string(from: Date())))"
    }

    // MARK: Queries

    func ev(_ r: Relic, _ ref: Refinement) -> Double {
        r.drops.reduce(0) { $0 + ref.chance($1.rarity) * (items[$1.name]?.plat ?? 0) }
    }

    /// Expected value when everyone in the squad cracks the same relic and you take the best reward.
    func evShare(_ r: Relic, _ ref: Refinement, players: Int = 4) -> Double {
        let outcomes = r.drops
            .map { (v: items[$0.name]?.plat ?? 0, p: ref.chance($0.rarity)) }
            .sorted { $0.v < $1.v }
        var cum = 0.0, prevPow = 0.0, e = 0.0
        for o in outcomes {
            cum += o.p
            let pw = pow(min(cum, 1), Double(players))
            e += o.v * (pw - prevPow)
            prevPow = pw
        }
        return e
    }

    func relicPrice(_ r: Relic) -> Double? {
        priceMap["\(r.id) Relic"]?.plat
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
