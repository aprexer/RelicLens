// Relic Planner maths: squad-size value, "at least one" odds, upgrade value, sorting and
// filtering for the Relics tab. Pure functions so the test suite can check every number.
//
// Value model (documented in the Relics tab and README, unlike AlecaFrame's):
// - Prices are the WFInfo feed's `custom_avg` (warframe.market average), ducats from the
//   WFInfo item feed.
// - "Expected value" at squad size N is E[best reward among N cracks of this relic], with plat
//   and ducats worked out separately. Solo (N = 1) is the plain average per crack.
// - "Chance of at least one" for a drop is 1 − (1 − p)^N.

import Foundation

enum RelicPlannerSort: String, CaseIterable, Identifiable, Sendable {
    case platProfit = "Platinum value"
    case ducatProfit = "Ducat value"
    case missingItems = "Missing items (best for MR)"
    case upgradePlat = "Best to upgrade (plat)"
    case upgradeDucats = "Best to upgrade (ducats)"
    case amount = "Amount owned"
    case name = "Name"

    var id: String { rawValue }
}

struct RelicPlannerFilter: Equatable, Sendable {
    var onlyOwned = false
    var hideVaulted = false
    var tenOrMore = false
    var hideAllRewardsOwned = false
}

/// What the planner needs to know about the player, so the maths stays testable.
struct RelicPlannerContext {
    var plat: (String) -> Double
    var ducats: (String) -> Double
    var ownedItem: (String) -> Int
    var ownedRelic: (String) -> Int          // relic ID, e.g. "Axi A1"
    var setForPart: (String) -> String?      // part name -> Prime set ID, e.g. "Ash Prime"
    var isMastered: (String) -> Bool         // Prime set ID
}

enum RelicPlanner {
    /// Void Traces to refine an Intact relic to each level.
    static func traceCost(_ r: Refinement) -> Int {
        switch r {
        case .intact: return 0
        case .exceptional: return 25
        case .flawless: return 50
        case .radiant: return 100
        }
    }

    /// Expected value of the best of `squad` independent draws. `outcomes` holds each drop's
    /// value and chance; their chances should sum to 1.
    static func expectedBest(_ outcomes: [(v: Double, p: Double)], squad: Int) -> Double {
        let n = Double(max(1, min(squad, 4)))
        // The published odds are rounded (3 × 23.33% + 2 × 13% + 4% = 99.99%), so normalise.
        let total = outcomes.reduce(0) { $0 + max(0, $1.p) }
        guard total > 0 else { return 0 }
        var cum = 0.0, prevPow = 0.0, e = 0.0
        for o in outcomes.sorted(by: { $0.v < $1.v }) {
            cum += max(0, o.p) / total
            let pw = pow(min(cum, 1), n)
            e += o.v * (pw - prevPow)
            prevPow = pw
        }
        return e
    }

    static func atLeastOne(_ p: Double, squad: Int) -> Double {
        1 - pow(1 - min(max(p, 0), 1), Double(max(1, min(squad, 4))))
    }

    static func value(_ r: Relic, _ ref: Refinement, squad: Int, ducats: Bool, ctx: RelicPlannerContext) -> Double {
        expectedBest(r.drops.map { (v: ducats ? ctx.ducats($0.name) : ctx.plat($0.name), p: ref.chance($0.rarity)) },
                     squad: squad)
    }

    /// Extra value per 100 Void Traces from refining Intact to Radiant, at this squad size.
    static func upgradeGainPer100Traces(_ r: Relic, squad: Int, ducats: Bool, ctx: RelicPlannerContext) -> Double {
        let gain = value(r, .radiant, squad: squad, ducats: ducats, ctx: ctx)
            - value(r, .intact, squad: squad, ducats: ducats, ctx: ctx)
        return gain / Double(traceCost(.radiant)) * 100
    }

    /// Drops you don't own whose Prime you haven't mastered yet. Forma and other non-set
    /// drops never count.
    static func missingItems(_ r: Relic, ctx: RelicPlannerContext) -> Int {
        r.drops.filter { d in
            guard let set = ctx.setForPart(d.name) else { return false }
            return ctx.ownedItem(d.name) == 0 && !ctx.isMastered(set)
        }.count
    }

    static func allRewardsOwned(_ r: Relic, ctx: RelicPlannerContext) -> Bool {
        let setDrops = r.drops.filter { ctx.setForPart($0.name) != nil }
        return !setDrops.isEmpty && setDrops.allSatisfy { ctx.ownedItem($0.name) > 0 || ctx.isMastered(ctx.setForPart($0.name)!) }
    }

    static func matches(_ r: Relic, filter: RelicPlannerFilter, ctx: RelicPlannerContext) -> Bool {
        let owned = ctx.ownedRelic(r.id)
        if filter.onlyOwned && owned == 0 { return false }
        if filter.tenOrMore && owned < 10 { return false }
        if filter.hideVaulted && r.vaulted { return false }
        if filter.hideAllRewardsOwned && allRewardsOwned(r, ctx: ctx) { return false }
        return true
    }

    /// The number a relic is sorted by (higher first, except Name).
    static func score(_ r: Relic, sort: RelicPlannerSort, ref: Refinement, squad: Int, ctx: RelicPlannerContext) -> Double {
        switch sort {
        case .platProfit: return value(r, ref, squad: squad, ducats: false, ctx: ctx)
        case .ducatProfit: return value(r, ref, squad: squad, ducats: true, ctx: ctx)
        case .missingItems: return Double(missingItems(r, ctx: ctx))
        case .upgradePlat: return upgradeGainPer100Traces(r, squad: squad, ducats: false, ctx: ctx)
        case .upgradeDucats: return upgradeGainPer100Traces(r, squad: squad, ducats: true, ctx: ctx)
        case .amount: return Double(ctx.ownedRelic(r.id))
        case .name: return 0
        }
    }

    static func sorted(_ relics: [Relic], sort: RelicPlannerSort, ref: Refinement, squad: Int,
                       ctx: RelicPlannerContext) -> [Relic] {
        if sort == .name { return relics.sorted { $0.id < $1.id } }
        let scored = relics.map { (r: $0, s: score($0, sort: sort, ref: ref, squad: squad, ctx: ctx),
                                   tie: value($0, ref, squad: squad, ducats: sort == .ducatProfit || sort == .upgradeDucats, ctx: ctx)) }
        return scored.sorted { a, b in
            if a.s != b.s { return a.s > b.s }
            if a.tie != b.tie { return a.tie > b.tie }
            return a.r.id < b.r.id
        }.map(\.r)
    }

    /// Short text for a relic's row in the list.
    static func label(_ r: Relic, sort: RelicPlannerSort, ref: Refinement, squad: Int, ctx: RelicPlannerContext) -> String {
        switch sort {
        case .ducatProfit: return String(format: "%.0fd", value(r, ref, squad: squad, ducats: true, ctx: ctx))
        case .missingItems: return "\(missingItems(r, ctx: ctx)) missing"
        case .upgradePlat: return String(format: "+%.1fp / 100 traces", upgradeGainPer100Traces(r, squad: squad, ducats: false, ctx: ctx))
        case .upgradeDucats: return String(format: "+%.0fd / 100 traces", upgradeGainPer100Traces(r, squad: squad, ducats: true, ctx: ctx))
        case .amount: return "×\(ctx.ownedRelic(r.id))"
        case .platProfit, .name: return String(format: "%.1fp", value(r, ref, squad: squad, ducats: false, ctx: ctx))
        }
    }

    // MARK: - T-024: In-Game Relic Recommendation List

    /// Detects the fissure's era from visible grid relics (returns nil when multiple eras are mixed).
    static func detectEra(from hits: [RelicHit]) -> String? {
        guard !hits.isEmpty else { return nil }
        var counts: [String: Int] = [:]
        for h in hits {
            if let era = h.relicID.split(separator: " ").first.map(String.init), !era.isEmpty {
                counts[era, default: 0] += 1
            }
        }
        guard let top = counts.max(by: { $0.value < $1.value }) else { return nil }
        return Double(top.value) / Double(hits.count) >= 0.70 ? top.key : nil
    }

    /// Top `limit` owned relics (optionally filtered to the fissure's era) ranked by the Relic Planner's
    /// active sort, refinement, and squad size, flagging which ones are currently visible on screen.
    static func recommendations(relics: [Relic],
                                era: String?,
                                visibleIDs: Set<String>,
                                sort: RelicPlannerSort,
                                ref: Refinement,
                                squad: Int,
                                limit: Int = 7,
                                ctx: RelicPlannerContext) -> [RelicRecommendationItem] {
        let pool = relics.filter { r in
            guard ctx.ownedRelic(r.id) > 0 else { return false }
            if let era {
                let relicEra = r.id.split(separator: " ").first.map(String.init) ?? ""
                return relicEra.caseInsensitiveCompare(era) == .orderedSame
            }
            return true
        }
        guard !pool.isEmpty else { return [] }
        let ranked = sorted(pool, sort: sort, ref: ref, squad: squad, ctx: ctx)
        return ranked.prefix(max(1, limit)).enumerated().map { idx, r in
            RelicRecommendationItem(rank: idx + 1,
                                    relic: r,
                                    ownedCount: ctx.ownedRelic(r.id),
                                    metricLabel: label(r, sort: sort, ref: ref, squad: squad, ctx: ctx),
                                    platValue: value(r, ref, squad: squad, ducats: false, ctx: ctx),
                                    ducatValue: value(r, ref, squad: squad, ducats: true, ctx: ctx),
                                    isVisibleOnScreen: visibleIDs.contains(r.id))
        }
    }

    // MARK: - T-029: Exact Per-Part Prime Completion Odds From Owned Relics

    /// Exact solo probability of obtaining at least `missingCount` copies of a single part before
    /// your owned relics run out, using Poisson-Binomial dynamic programming across all owned relics
    /// that drop the part (supports both k = 1 and dual-part k = 2+ requirements with zero approximation).
    static func partCompletionProbability(missingCount: Int, relicDrops: [(chance: Double, ownedCount: Int)]) -> Double {
        if missingCount <= 0 { return 1.0 }
        let totalCopies = relicDrops.reduce(0) { $0 + max(0, $1.ownedCount) }
        if totalCopies < missingCount { return 0.0 }

        var dp = [Double](repeating: 0.0, count: missingCount + 1)
        dp[0] = 1.0
        for entry in relicDrops {
            let p = min(max(entry.chance, 0.0), 1.0)
            let copies = max(0, entry.ownedCount)
            guard copies > 0, p > 0 else { continue }
            for _ in 0..<copies {
                // Step backwards so each draw updates from the previous state.
                dp[missingCount] = min(1.0, dp[missingCount] + dp[missingCount - 1] * p)
                if missingCount >= 2 {
                    for j in stride(from: missingCount - 1, through: 1, by: -1) {
                        dp[j] = dp[j] * (1.0 - p) + dp[j - 1] * p
                    }
                }
                dp[0] *= (1.0 - p)
            }
        }
        return min(max(dp[missingCount], 0.0), 1.0)
    }

    /// Exact solo chance of getting every missing part of one set by cracking all owned relics once.
    /// Parts are tracked together because each crack gives exactly one reward: a relic that drops two
    /// missing parts can only supply one of them per copy, so multiplying per-part odds would overstate it.
    /// `missing[j]` is how many of part j are still needed. Each relic entry maps a part index to that
    /// part's chance from one crack, with `ownedCount` copies of the relic.
    static func setCompletionProbability(missing: [Int],
                                         relicDrops: [(chances: [Int: Double], ownedCount: Int)]) -> Double {
        let need = missing.map { max(0, $0) }
        if need.allSatisfy({ $0 == 0 }) { return 1.0 }
        let totalCopies = relicDrops.reduce(0) { $0 + max(0, $1.ownedCount) }
        if totalCopies < need.reduce(0, +) { return 0.0 }

        // Mixed-radix state: digit j = copies of part j collected so far, capped at need[j].
        var strides: [Int] = []
        var states = 1
        for n in need {
            strides.append(states)
            states *= n + 1
            // Real sets have at most ~5 parts needing 1–2 copies (≤ 243 states). Guard against odd input.
            if states > 50_000 { return productFallback(need: need, relicDrops: relicDrops) }
        }

        var dp = [Double](repeating: 0, count: states)
        dp[0] = 1
        for entry in relicDrops {
            let outcomes = entry.chances
                .filter { $0.key >= 0 && $0.key < need.count && need[$0.key] > 0 && $0.value > 0 }
                .map { (part: $0.key, p: min($0.value, 1)) }
            guard entry.ownedCount > 0, !outcomes.isEmpty else { continue }
            let stay = max(0, 1 - outcomes.reduce(0) { $0 + $1.p })
            for _ in 0..<entry.ownedCount {
                var next = [Double](repeating: 0, count: states)
                for s in 0..<states where dp[s] > 0 {
                    let mass = dp[s]
                    next[s] += mass * stay
                    for o in outcomes {
                        let digit = (s / strides[o.part]) % (need[o.part] + 1)
                        next[digit < need[o.part] ? s + strides[o.part] : s] += mass * o.p
                    }
                }
                dp = next
            }
        }
        return min(max(dp[states - 1], 0), 1)
    }

    /// Per-part product, used only if a set is too large for the exact joint calculation.
    private static func productFallback(need: [Int], relicDrops: [(chances: [Int: Double], ownedCount: Int)]) -> Double {
        var overall = 1.0
        for (j, n) in need.enumerated() where n > 0 {
            let drops = relicDrops.compactMap { e in e.chances[j].map { (chance: $0, ownedCount: e.ownedCount) } }
            overall *= partCompletionProbability(missingCount: n, relicDrops: drops)
        }
        return overall
    }

    /// Computes solo completion odds from owned relics for every unmastered Prime set, sorted most likely first.
    static func primeCompletionOdds(sets: [PrimeSet],
                                    mastered: Set<String>,
                                    refinement: Refinement,
                                    relicsDropping: (String) -> [(relic: Relic, rarity: Rarity)],
                                    ownedItem: (String) -> Int,
                                    ownedRelic: (String) -> Int) -> [PrimeRelicOdds] {
        var results: [PrimeRelicOdds] = []
        for pSet in sets where !mastered.contains(pSet.id) {
            var partOdds: [PartRelicOdds] = []
            var totalMissingUnits = 0
            var missing: [Int] = []
            // Per owned relic: copies owned, and each missing part's chance from one crack.
            var byRelic: [String: (count: Int, chances: [Int: Double])] = [:]
            var relicOrder: [String] = []

            for part in pSet.parts {
                let req = max(1, part.requiredCount)
                let have = ownedItem(part.name)
                let miss = max(0, req - have)
                totalMissingUnits += miss
                if miss == 0 {
                    partOdds.append(PartRelicOdds(partName: part.name, missingCount: 0, probability: 1.0, ownedRelicsCount: 0))
                    continue
                }
                let partIndex = missing.count
                missing.append(miss)
                var dropsForDP: [(chance: Double, ownedCount: Int)] = []
                var ownedForPart = 0
                for (relic, rarity) in relicsDropping(part.name) {
                    let count = ownedRelic(relic.id)
                    guard count > 0 else { continue }
                    // Normalise the relic's drop table just like expectedBest (D-014).
                    let totalP = relic.drops.reduce(0.0) { $0 + refinement.chance($1.rarity) }
                    let p = totalP > 0 ? refinement.chance(rarity) / totalP : refinement.chance(rarity)
                    dropsForDP.append((p, count))
                    ownedForPart += count
                    if byRelic[relic.id] == nil {
                        byRelic[relic.id] = (count, [:])
                        relicOrder.append(relic.id)
                    }
                    byRelic[relic.id]?.chances[partIndex, default: 0] += p
                }
                let prob = partCompletionProbability(missingCount: miss, relicDrops: dropsForDP)
                partOdds.append(PartRelicOdds(partName: part.name, missingCount: miss, probability: prob, ownedRelicsCount: ownedForPart))
            }

            let relicDrops = relicOrder.compactMap { id in byRelic[id].map { (chances: $0.chances, ownedCount: $0.count) } }
            let overall = totalMissingUnits == 0 ? 1.0 : setCompletionProbability(missing: missing, relicDrops: relicDrops)
            let totalRelicCopies = relicDrops.reduce(0) { $0 + $1.ownedCount }
            results.append(PrimeRelicOdds(primeSet: pSet,
                                          completionProbability: overall,
                                          missingUnits: totalMissingUnits,
                                          totalRelevantOwnedRelics: totalRelicCopies,
                                          partOdds: partOdds))
        }
        return results.sorted { a, b in
            if abs(a.completionProbability - b.completionProbability) > 1e-6 {
                return a.completionProbability > b.completionProbability
            }
            if a.totalRelevantOwnedRelics != b.totalRelevantOwnedRelics {
                return a.totalRelevantOwnedRelics > b.totalRelevantOwnedRelics
            }
            return a.primeSet.id < b.primeSet.id
        }
    }
}

struct RelicRecommendationItem: Identifiable, Sendable {
    var id: String { relic.id }
    let rank: Int
    let relic: Relic
    let ownedCount: Int
    let metricLabel: String
    let platValue: Double
    let ducatValue: Double
    let isVisibleOnScreen: Bool
}

struct PartRelicOdds: Identifiable, Equatable, Sendable {
    var id: String { partName }
    let partName: String
    let missingCount: Int
    let probability: Double
    let ownedRelicsCount: Int
}

struct PrimeRelicOdds: Identifiable, Equatable, Sendable {
    var id: String { primeSet.id }
    let primeSet: PrimeSet
    let completionProbability: Double
    let missingUnits: Int
    let totalRelevantOwnedRelics: Int
    let partOdds: [PartRelicOdds]
}
