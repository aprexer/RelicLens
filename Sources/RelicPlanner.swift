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
}
