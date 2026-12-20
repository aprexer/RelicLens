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

/// A trade seen on the trade confirmation screen. The trade can still be cancelled at that
/// point, so it only becomes a `TradeRecord` once it's confirmed: automatically when the
/// platinum counter moves by the trade's net plat, or by the user in the Trades tab.
struct DetectedTradeCandidate: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    let detectedAt: Date
    var partner: String
    var itemsGiven: [String]
    var platGiven: Int
    var itemsReceived: [String]
    var platReceived: Int
    /// Platinum shown on screen shortly before the trade, if a recent reading existed.
    var platBefore: Int?
    var proofFilename: String?

    var netPlat: Int { platReceived - platGiven }
}

enum TradeCompletion {
    /// How long after detection a platinum change can still confirm a trade automatically.
    static let autoConfirmWindow: TimeInterval = 15 * 60
    /// How old the last platinum reading may be to count as the "before" value.
    static let platBeforeMaxAge: TimeInterval = 10 * 60

    /// True when the platinum counter moved by exactly the trade's net plat. Trades with no
    /// plat involved (item swaps) can't be confirmed this way and need the user.
    static func platinumConfirms(before: Int?, after: Int, netPlat: Int) -> Bool {
        guard let before, netPlat != 0 else { return false }
        return after - before == netPlat
    }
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

struct TradeHistoryExportPayload: Codable, Sendable {
    let exportedAt: Date
    let trades: [TradeRecord]
    let currencyHistory: [CurrencySnapshot]
}

@MainActor
final class TradeStore: ObservableObject {
    static let shared = TradeStore()

    @Published private(set) var trades: [TradeRecord] = []
    @Published private(set) var pendingConfirmations: [PendingListingConfirmation] = []
    @Published private(set) var currencyHistory: [CurrencySnapshot] = []
    /// Trades seen on the confirmation screen that haven't been confirmed as completed yet.
    @Published private(set) var unconfirmedTrades: [DetectedTradeCandidate] = []

    /// The user's current warframe.market orders, for matching auto-confirmed sales.
    var ordersProvider: @MainActor () -> [MyMarketOrder] = { MarketStore.shared.myOrders }

    private let tradesURL: URL
    private let pendingURL: URL
    private let detectedURL: URL
    private let currencyURL: URL
    let proofsDir: URL

    init(directory: URL? = nil) {
        let dir = directory ?? DataStore.appSupportDir
        let proofs = dir.appendingPathComponent("trades")
        try? FileManager.default.createDirectory(at: proofs, withIntermediateDirectories: true)
        self.tradesURL = dir.appendingPathComponent("trades.json")
        self.pendingURL = dir.appendingPathComponent("pending_listing_updates.json")
        self.detectedURL = dir.appendingPathComponent("unconfirmed_trades.json")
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
                     adjustInventory: InventoryStore? = nil,
                     existingProofFilename: String? = nil,
                     timestamp: Date = Date()) -> TradeRecord {
        let tradeID = UUID()
        var proofFile: String? = existingProofFilename
        if proofFile == nil, keepProof, let proofImage {
            proofFile = saveProofImage(proofImage, tradeID: tradeID)
        }
        let cleanPartner = partner.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = TradeRecord(id: tradeID,
                                 timestamp: timestamp,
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

    // MARK: Detected Trades (held until the trade is known to have completed)

    /// Holds a trade seen on the confirmation screen. Repeated sightings of the same trade
    /// within two minutes update the existing entry instead of adding another.
    @discardableResult
    func stageDetectedTrade(partner: String, itemsGiven: [String], platGiven: Int,
                            itemsReceived: [String], platReceived: Int,
                            proofImage: CGImage? = nil, keepProof: Bool = false,
                            now: Date = Date()) -> DetectedTradeCandidate {
        var platBefore: Int?
        if let last = currencyHistory.last, now.timeIntervalSince(last.timestamp) <= TradeCompletion.platBeforeMaxAge {
            platBefore = last.platinum
        }
        let cleanPartner = partner.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = unconfirmedTrades.firstIndex(where: {
            $0.partner == (cleanPartner.isEmpty ? "Unknown" : cleanPartner)
                && $0.itemsGiven == itemsGiven && $0.itemsReceived == itemsReceived
                && $0.platGiven == max(0, platGiven) && $0.platReceived == max(0, platReceived)
                && now.timeIntervalSince($0.detectedAt) < 120
        }) {
            return unconfirmedTrades[i]
        }
        let id = UUID()
        var proof: String?
        if keepProof, let proofImage { proof = saveProofImage(proofImage, tradeID: id) }
        let c = DetectedTradeCandidate(id: id, detectedAt: now,
                                       partner: cleanPartner.isEmpty ? "Unknown" : cleanPartner,
                                       itemsGiven: itemsGiven, platGiven: max(0, platGiven),
                                       itemsReceived: itemsReceived, platReceived: max(0, platReceived),
                                       platBefore: platBefore, proofFilename: proof)
        unconfirmedTrades.insert(c, at: 0)
        saveDetected()
        return c
    }

    /// Records a detected trade as completed (the user confirmed it, or the plat counter did).
    @discardableResult
    func confirmDetectedTrade(id: UUID, note: String = "Confirmed after the trade confirmation screen") -> TradeRecord? {
        guard let c = unconfirmedTrades.first(where: { $0.id == id }) else { return nil }
        unconfirmedTrades.removeAll { $0.id == id }
        saveDetected()
        return recordTrade(partner: c.partner, itemsGiven: c.itemsGiven, platGiven: c.platGiven,
                           itemsReceived: c.itemsReceived, platReceived: c.platReceived, note: note,
                           activeOrders: ordersProvider(), existingProofFilename: c.proofFilename,
                           timestamp: c.detectedAt)
    }

    /// Drops a detected trade that didn't go through, with its screenshot.
    func discardDetectedTrade(id: UUID) {
        guard let c = unconfirmedTrades.first(where: { $0.id == id }) else { return }
        if let f = c.proofFilename {
            try? FileManager.default.removeItem(at: proofsDir.appendingPathComponent(f))
        }
        unconfirmedTrades.removeAll { $0.id == id }
        saveDetected()
    }

    /// Confirms a detected trade whose net plat uniquely matches a change in the platinum counter.
    /// If two candidates share the same `platBefore` and `netPlat` (e.g. a cancelled 20p trade
    /// followed by a completed 20p trade), leave them for the user so both aren't confirmed at once.
    private func autoConfirmDetected(with reading: CurrencyReading, now: Date) {
        let matches = unconfirmedTrades.filter {
            now.timeIntervalSince($0.detectedAt) <= TradeCompletion.autoConfirmWindow
                && TradeCompletion.platinumConfirms(before: $0.platBefore, after: reading.platinum, netPlat: $0.netPlat)
        }
        guard matches.count == 1, let only = matches.first else { return }
        confirmDetectedTrade(id: only.id, note: "Detected; confirmed by the platinum counter changing by \(only.netPlat)p")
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
        autoConfirmDetected(with: reading, now: now)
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

    /// Exports Credits & Platinum history as CSV (`Timestamp,Credits,Platinum`) (T-030).
    func exportCurrencyCSV() -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["Timestamp,Credits,Platinum"]
        for snap in currencyHistory {
            lines.append("\(iso.string(from: snap.timestamp)),\(snap.credits),\(snap.platinum)")
        }
        return lines.joined(separator: "\n")
    }

    /// Exports both trades and currency history as pretty-printed ISO-8601 JSON (T-030).
    func exportCombinedJSON(now: Date = Date()) -> Data {
        let payload = TradeHistoryExportPayload(exportedAt: now, trades: trades, currencyHistory: currencyHistory)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return (try? enc.encode(payload)) ?? Data("{}".utf8)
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

    func pruneExpiredProofs(retentionDays: Int, now: Date = Date()) {
        guard retentionDays > 0 else { return }
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86_400)
        var tradesChanged = false
        for i in trades.indices {
            if let file = trades[i].proofFilename, trades[i].timestamp < cutoff {
                try? FileManager.default.removeItem(at: proofsDir.appendingPathComponent(file))
                trades[i].proofFilename = nil
                tradesChanged = true
            }
        }
        if tradesChanged { saveTrades() }

        var detectedChanged = false
        for i in unconfirmedTrades.indices {
            if let file = unconfirmedTrades[i].proofFilename, unconfirmedTrades[i].detectedAt < cutoff {
                try? FileManager.default.removeItem(at: proofsDir.appendingPathComponent(file))
                unconfirmedTrades[i].proofFilename = nil
                detectedChanged = true
            }
        }
        if detectedChanged { saveDetected() }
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
        if let d = try? Data(contentsOf: detectedURL),
           let dec = try? JSONDecoder().decode([DetectedTradeCandidate].self, from: d) {
            unconfirmedTrades = dec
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

    private func saveDetected() {
        guard let d = try? JSONEncoder().encode(unconfirmedTrades) else { return }
        try? d.write(to: detectedURL, options: .atomic)
    }

    private func saveCurrency() {
        guard let d = try? JSONEncoder().encode(currencyHistory) else { return }
        try? d.write(to: currencyURL, options: .atomic)
    }
}
