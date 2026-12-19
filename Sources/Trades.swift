// Local trade history, opt-in local trade proof snapshots, confirm-to-update warframe.market
// order prompts, currency counter history, and free trading analytics.

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct TradeRecord: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    let timestamp: Date
    var partner: String
    var itemsGiven: [String]
    var platGiven: Int
    var itemsReceived: [String]
    var platReceived: Int
    var note: String
    var proofFilename: String?

    var netPlat: Int { platReceived - platGiven }
    var isSale: Bool { platReceived > platGiven }
    var isPurchase: Bool { platGiven > platReceived }
}

/// A detected or logged sale matching one of the user's warframe.market listings.
/// Rule 4 / D-006: listing updates always wait for the user's confirmation.
struct PendingListingConfirmation: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    let tradeID: UUID
    let orderID: String
    let itemName: String
    let salePlat: Int
    let listedPlat: Int
    let currentQuantity: Int
    let soldQuantity: Int
    let createdAt: Date
}

struct CurrencySnapshot: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    let timestamp: Date
    let credits: Int
    let platinum: Int
}

struct ItemTradeStat: Identifiable, Equatable, Sendable {
    var id: String { itemName }
    let itemName: String
    let tradesCount: Int
    let totalPlat: Int
}

struct PartnerTradeStat: Identifiable, Equatable, Sendable {
    var id: String { partner }
    let partner: String
    let tradesCount: Int
    let netPlat: Int
}

struct TradingAnalytics: Equatable, Sendable {
    let totalTrades: Int
    let salesCount: Int
    let purchasesCount: Int
    let platEarnedAllTime: Int
    let platSpentAllTime: Int
    let netPlatAllTime: Int
    let netPlat7d: Int
    let netPlat30d: Int
    let averageSalePlat: Double
    let topSoldItems: [ItemTradeStat]
    let topPartners: [PartnerTradeStat]
}

@MainActor
final class TradeStore: ObservableObject {
    static let shared = TradeStore()

    @Published private(set) var trades: [TradeRecord] = []
    @Published private(set) var pendingConfirmations: [PendingListingConfirmation] = []
    @Published private(set) var currencyHistory: [CurrencySnapshot] = []

    private let tradesURL: URL
    private let pendingURL: URL
    private let currencyURL: URL
    let proofsDir: URL

    init(directory: URL? = nil) {
        let dir = directory ?? DataStore.appSupportDir
        let proofs = dir.appendingPathComponent("trades")
        try? FileManager.default.createDirectory(at: proofs, withIntermediateDirectories: true)
        self.tradesURL = dir.appendingPathComponent("trades.json")
        self.pendingURL = dir.appendingPathComponent("pending_listing_updates.json")
        self.currencyURL = dir.appendingPathComponent("currency_history.json")
        self.proofsDir = proofs
        load()
    }

    // MARK: Recording Trades & Confirm-to-Update Listings

    @discardableResult
    func recordTrade(partner: String, itemsGiven: [String], platGiven: Int,
                     itemsReceived: [String], platReceived: Int, note: String = "",
                     proofImage: CGImage? = nil, keepProof: Bool = false,
                     activeOrders: [MyMarketOrder] = [],
                     adjustInventory: InventoryStore? = nil) -> TradeRecord {
        let tradeID = UUID()
        var proofFile: String?
        if keepProof, let proofImage {
            proofFile = saveProofImage(proofImage, tradeID: tradeID)
        }
        let cleanPartner = partner.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = TradeRecord(id: tradeID,
                                 timestamp: Date(),
                                 partner: cleanPartner.isEmpty ? "Unknown" : cleanPartner,
                                 itemsGiven: itemsGiven,
                                 platGiven: max(0, platGiven),
                                 itemsReceived: itemsReceived,
                                 platReceived: max(0, platReceived),
                                 note: note,
                                 proofFilename: proofFile)
        trades.insert(record, at: 0)
        saveTrades()

        if let inv = adjustInventory {
            for item in itemsGiven { inv.adjustCount(by: -1, for: item) }
            for item in itemsReceived { inv.adjustCount(by: 1, for: item) }
        }

        // Check whether any item sold matches an active warframe.market sell order.
        if platReceived > 0 {
            for soldItem in itemsGiven {
                let slug = PriceRow.marketSlug(for: soldItem)
                if let order = activeOrders.first(where: {
                    $0.type == "sell" && ($0.itemName.caseInsensitiveCompare(soldItem) == .orderedSame || $0.itemSlug == slug)
                }) {
                    let pending = PendingListingConfirmation(tradeID: tradeID,
                                                             orderID: order.id,
                                                             itemName: order.itemName,
                                                             salePlat: platReceived,
                                                             listedPlat: order.platinum,
                                                             currentQuantity: order.quantity,
                                                             soldQuantity: 1,
                                                             createdAt: Date())
                    pendingConfirmations.insert(pending, at: 0)
                    MacNotifier.post(
                        id: "sale-\(pending.id.uuidString)",
                        title: "Sale recorded: \(order.itemName)",
                        body: "Sold for \(platReceived)p. Open RelicLens to confirm updating your warframe.market listing."
                    )
                }
            }
            savePending()
        }
        return record
    }

    func removeTrade(id: UUID) {
        if let tr = trades.first(where: { $0.id == id }), let f = tr.proofFilename {
            try? FileManager.default.removeItem(at: proofsDir.appendingPathComponent(f))
        }
        trades.removeAll { $0.id == id }
        pendingConfirmations.removeAll { $0.tradeID == id }
        saveTrades()
        savePending()
    }

    func dismissConfirmation(id: UUID) {
        pendingConfirmations.removeAll { $0.id == id }
        savePending()
    }

    func approveConfirmation(id: UUID, using market: MarketStore) async throws {
        guard let item = pendingConfirmations.first(where: { $0.id == id }) else { return }
        try await market.confirmSaleOnOrder(id: item.orderID, soldQuantity: item.soldQuantity)
        pendingConfirmations.removeAll { $0.id == id }
        savePending()
    }

    // MARK: Currency History

    func recordCurrency(_ reading: CurrencyReading, now: Date = Date()) {
        guard reading.credits >= 0, reading.platinum >= 0 else { return }
        if let last = currencyHistory.last {
            if last.credits == reading.credits && last.platinum == reading.platinum {
                return
            }
        }
        currencyHistory.append(CurrencySnapshot(timestamp: now, credits: reading.credits, platinum: reading.platinum))
        if currencyHistory.count > 500 {
            currencyHistory = Array(currencyHistory.suffix(500))
        }
        saveCurrency()
    }

    // MARK: Analytics (Free, Local Only)

    func analytics(now: Date = Date()) -> TradingAnalytics {
        var sales = 0
        var purchases = 0
        var earned = 0
        var spent = 0
        var net7d = 0
        var net30d = 0
        var itemStats: [String: (count: Int, plat: Int)] = [:]
        var partnerStats: [String: (count: Int, net: Int)] = [:]

        let cut7 = now.addingTimeInterval(-7 * 86_400)
        let cut30 = now.addingTimeInterval(-30 * 86_400)

        for tr in trades {
            if tr.isSale { sales += 1 }
            if tr.isPurchase { purchases += 1 }
            earned += tr.platReceived
            spent += tr.platGiven
            if tr.timestamp >= cut7 { net7d += tr.netPlat }
            if tr.timestamp >= cut30 { net30d += tr.netPlat }

            if tr.isSale && !tr.itemsGiven.isEmpty {
                let perItem = tr.platReceived / max(1, tr.itemsGiven.count)
                for item in tr.itemsGiven {
                    let prev = itemStats[item] ?? (0, 0)
                    itemStats[item] = (prev.count + 1, prev.plat + perItem)
                }
            }
            if tr.partner != "Unknown" && !tr.partner.isEmpty {
                let prev = partnerStats[tr.partner] ?? (0, 0)
                partnerStats[tr.partner] = (prev.count + 1, prev.net + tr.netPlat)
            }
        }

        let topItems = itemStats.map { ItemTradeStat(itemName: $0.key, tradesCount: $0.value.count, totalPlat: $0.value.plat) }
            .sorted { ($0.totalPlat, $0.tradesCount) > ($1.totalPlat, $1.tradesCount) }
        let topPartners = partnerStats.map { PartnerTradeStat(partner: $0.key, tradesCount: $0.value.count, netPlat: $0.value.net) }
            .sorted { ($0.tradesCount, abs($0.netPlat)) > ($1.tradesCount, abs($1.netPlat)) }

        return TradingAnalytics(totalTrades: trades.count,
                                salesCount: sales,
                                purchasesCount: purchases,
                                platEarnedAllTime: earned,
                                platSpentAllTime: spent,
                                netPlatAllTime: earned - spent,
                                netPlat7d: net7d,
                                netPlat30d: net30d,
                                averageSalePlat: sales > 0 ? Double(earned) / Double(sales) : 0,
                                topSoldItems: Array(topItems.prefix(10)),
                                topPartners: Array(topPartners.prefix(10)))
    }

    func exportCSV() -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["Timestamp,Partner,ItemsGiven,PlatGiven,ItemsReceived,PlatReceived,NetPlat,Note"]
        for tr in trades {
            let given = tr.itemsGiven.joined(separator: " | ").replacingOccurrences(of: "\"", with: "'")
            let recv = tr.itemsReceived.joined(separator: " | ").replacingOccurrences(of: "\"", with: "'")
            let partner = tr.partner.replacingOccurrences(of: ",", with: " ")
            let note = tr.note.replacingOccurrences(of: "\"", with: "'")
            lines.append("\(iso.string(from: tr.timestamp)),\"\(partner)\",\"\(given)\",\(tr.platGiven),\"\(recv)\",\(tr.platReceived),\(tr.netPlat),\"\(note)\"")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Opt-in Local Proof Snapshots

    private func saveProofImage(_ image: CGImage, tradeID: UUID) -> String? {
        let name = "trade-\(tradeID.uuidString).png"
        let url = proofsDir.appendingPathComponent(name) as CFURL
        guard let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? name : nil
    }

    func pruneExpiredProofs(retentionDays: Int) {
        guard retentionDays > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)
        var changed = false
        for i in trades.indices {
            if let file = trades[i].proofFilename, trades[i].timestamp < cutoff {
                try? FileManager.default.removeItem(at: proofsDir.appendingPathComponent(file))
                trades[i].proofFilename = nil
                changed = true
            }
        }
        if changed { saveTrades() }
    }

    // MARK: Persistence

    private func load() {
        if let d = try? Data(contentsOf: tradesURL),
           let dec = try? JSONDecoder().decode([TradeRecord].self, from: d) {
            trades = dec
        }
        if let d = try? Data(contentsOf: pendingURL),
           let dec = try? JSONDecoder().decode([PendingListingConfirmation].self, from: d) {
            pendingConfirmations = dec
        }
        if let d = try? Data(contentsOf: currencyURL),
           let dec = try? JSONDecoder().decode([CurrencySnapshot].self, from: d) {
            currencyHistory = dec
        }
    }

    private func saveTrades() {
        guard let d = try? JSONEncoder().encode(trades) else { return }
        try? d.write(to: tradesURL, options: .atomic)
    }

    private func savePending() {
        guard let d = try? JSONEncoder().encode(pendingConfirmations) else { return }
        try? d.write(to: pendingURL, options: .atomic)
    }

    private func saveCurrency() {
        guard let d = try? JSONEncoder().encode(currencyHistory) else { return }
        try? d.write(to: currencyURL, options: .atomic)
    }
}
