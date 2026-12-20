// Polite warframe.market v2 client (live top orders, Keychain OAuth/token auth, user listings)
// and macOS notification price alerts.

import Foundation
import Security
import CryptoKit
import UserNotifications

// MARK: - Polite Rate Limiter (~2.8 req/s + 429 backoff)

actor MarketRateLimiter {
    static let shared = MarketRateLimiter()

    private let minInterval: TimeInterval = 0.36
    private var nextSlot: Date = .distantPast
    private var backoffUntil: Date = .distantPast
    private var consecutive429s = 0

    /// Waits for this caller's turn. The slot is reserved before any `await`, so callers that
    /// arrive together (the actor is reentrant across `sleep`) are spaced out, not sent at once.
    func acquire() async {
        let wait = reserveSlot(now: Date())
        if wait > 0 {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    /// Reserves the next free request slot and returns how long to wait for it.
    func reserveSlot(now: Date) -> TimeInterval {
        let start = max(now, backoffUntil, nextSlot)
        nextSlot = start.addingTimeInterval(minInterval)
        return start.timeIntervalSince(now)
    }

    func recordStatus(_ code: Int, retryAfterHeader: String?) {
        if code == 429 {
            consecutive429s += 1
            let headerSeconds = retryAfterHeader.flatMap(Double.init)
            let delay = headerSeconds ?? min(300, pow(3.0, Double(consecutive429s)) * 2.0)
            backoffUntil = Date().addingTimeInterval(delay)
        } else if (200..<300).contains(code) {
            consecutive429s = 0
        }
    }
}

// MARK: - Models

struct MarketError: LocalizedError, Equatable {
    let message: String
    /// The HTTP status warframe.market answered with, when there was an answer.
    let status: Int?
    init(_ message: String, status: Int? = nil) { self.message = message; self.status = status }
    var errorDescription: String? { message }
}

struct MarketOrder: Identifiable, Hashable, Sendable {
    let id: String
    let type: String            // "sell" or "buy"
    let platinum: Int
    let quantity: Int
    let perTrade: Int
    let rank: Int?
    let subtype: String?
    let sellerName: String
    let sellerStatus: String    // "ingame", "online", "offline"
    let sellerReputation: Int

    /// Standard warframe.market whisper text for clipboard copy (never typed automatically).
    func whisperText(itemName: String) -> String {
        let verb = type == "sell" ? "buy" : "sell"
        return "/w \(sellerName) Hi! I want to \(verb): \"\(itemName)\" for \(platinum) platinum. (warframe.market)"
    }
}

struct TopOrdersResult: Sendable {
    let slug: String
    let sell: [MarketOrder]     // lowest online sellers (people you buy from)
    let buy: [MarketOrder]      // highest online buyers (people you sell to)
    let fetchedAt: Date
}

struct MarketUserProfile: Codable, Equatable, Sendable {
    let id: String
    let ingameName: String
    let slug: String
    var status: String
    let reputation: Int
}

struct MyMarketOrder: Identifiable, Hashable, Sendable {
    let id: String
    let itemId: String
    var itemName: String
    var itemSlug: String
    let type: String            // "sell" or "buy"
    var platinum: Int
    var quantity: Int
    var perTrade: Int
    var visible: Bool
    let rank: Int?
    let subtype: String?
    let updatedAt: String
}

/// Read-only audit of the player's active warframe.market listings against scanned inventory (T-026).
struct OrderAuditSummary: Equatable, Sendable {
    let totalSellListedPlat: Int
    let totalBuyListedPlat: Int
    let visibleSellCount: Int
    let visibleBuyCount: Int
    let hiddenCount: Int
    let overListedOrderIDs: Set<String>
}

struct LiveMarketQuote: Equatable, Sendable {
    let wts: Int?       // lowest online sell price
    let wtb: Int?       // highest online buy price
    let fetchedAt: Date
}

// MARK: - Keychain Storage (Rule 4 / D-006: tokens in Keychain only)

protocol SecretStorage: Sendable {
    func save(account: String, secret: String) -> Bool
    func load(account: String) -> String?
    func delete(account: String)
}

struct KeychainStore: SecretStorage {
    let service: String

    init(service: String = "com.ben.reliclens.warframemarket") {
        self.service = service
    }

    func save(account: String, secret: String) -> Bool {
        let data = Data(secret.utf8)
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Used by offline unit tests so tests never prompt or modify the developer's macOS Keychain.
final class MemorySecretStore: SecretStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var map: [String: String] = [:]

    func save(account: String, secret: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        map[account] = secret
        return true
    }

    func load(account: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return map[account]
    }

    func delete(account: String) {
        lock.lock(); defer { lock.unlock() }
        map.removeValue(forKey: account)
    }
}

// MARK: - OAuth2 PKCE Helper

enum OAuthPKCE {
    struct Challenge: Sendable, Equatable {
        let verifier: String
        let challenge: String
        let state: String
    }

    static func generate() -> Challenge {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URL(Data(bytes))
        let digest = SHA256.hash(data: Data(verifier.utf8))
        let challenge = base64URL(Data(digest))

        var stateBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, stateBytes.count, &stateBytes)
        let state = base64URL(Data(stateBytes))
        return Challenge(verifier: verifier, challenge: challenge, state: state)
    }

    static func challenge(forVerifier verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func authorizeURL(clientID: String, redirectURI: String, challenge: Challenge,
                             scope: String = "profile orders") -> URL? {
        var comps = URLComponents(string: "https://warframe.market/oauth/authorize")
        comps?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_challenge", value: challenge.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: challenge.state),
            URLQueryItem(name: "scope", value: scope)
        ]
        return comps?.url
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - JSON Parsing Helpers

enum MarketParser {
    static func cleanPastedToken(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("bearer ") {
            s = String(s.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if s.hasPrefix("JWT=") {
            s = String(s.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let semi = s.firstIndex(of: ";") {
            s = String(s[..<semi]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    static func parseTopOrders(_ data: Data, slug: String) throws -> TopOrdersResult {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw MarketError("Unexpected response from warframe.market.")
        }
        if let err = root["error"] as? [String: Any], !err.isEmpty {
            let msg = (err["request"] as? [String])?.first ?? "Item not found on warframe.market."
            throw MarketError(msg)
        }
        guard let payload = root["data"] as? [String: Any] else {
            throw MarketError("No order data returned.")
        }
        let sells = ((payload["sell"] as? [[String: Any]]) ?? []).compactMap { parseOrder($0, defaultType: "sell") }
            .sorted { $0.platinum < $1.platinum }
        let buys = ((payload["buy"] as? [[String: Any]]) ?? []).compactMap { parseOrder($0, defaultType: "buy") }
            .sorted { $0.platinum > $1.platinum }
        return TopOrdersResult(slug: slug, sell: Array(sells.prefix(5)), buy: Array(buys.prefix(5)), fetchedAt: Date())
    }

    private static func parseOrder(_ o: [String: Any], defaultType: String) -> MarketOrder? {
        guard let id = o["id"] as? String,
              let plat = intVal(o["platinum"]) else { return nil }
        let qty = intVal(o["quantity"]) ?? 1
        let per = intVal(o["perTrade"]) ?? 1
        let user = (o["user"] as? [String: Any]) ?? [:]
        let name = (user["ingameName"] as? String) ?? (user["slug"] as? String) ?? "Unknown"
        let status = (user["status"] as? String) ?? "online"
        let rep = intVal(user["reputation"]) ?? 0
        return MarketOrder(id: id,
                           type: (o["type"] as? String) ?? defaultType,
                           platinum: plat,
                           quantity: qty,
                           perTrade: per,
                           rank: intVal(o["rank"]),
                           subtype: o["subtype"] as? String,
                           sellerName: name,
                           sellerStatus: status,
                           sellerReputation: rep)
    }

    static func parseProfile(_ data: Data) throws -> MarketUserProfile {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let u = root["data"] as? [String: Any],
              let id = u["id"] as? String else {
            throw MarketError("Couldn't read warframe.market profile. Check that your token is valid and hasn't expired.")
        }
        let ign = (u["ingameName"] as? String) ?? (u["slug"] as? String) ?? "Tenno"
        let slug = (u["slug"] as? String) ?? ign.lowercased()
        let status = (u["status"] as? String) ?? "online"
        let rep = intVal(u["reputation"]) ?? 0
        return MarketUserProfile(id: id, ingameName: ign, slug: slug, status: status, reputation: rep)
    }

    static func parseMyOrders(_ data: Data, itemByID: [String: (name: String, slug: String)]) -> [MyMarketOrder] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        let arr: [[String: Any]]
        if let list = root["data"] as? [[String: Any]] {
            arr = list
        } else if let obj = root["data"] as? [String: Any] {
            let s = (obj["sell"] as? [[String: Any]]) ?? []
            let b = (obj["buy"] as? [[String: Any]]) ?? []
            arr = s + b
        } else {
            return []
        }
        return arr.compactMap { parseMySingleOrder($0, itemByID: itemByID) }
    }

    static func parseMySingleOrder(_ o: [String: Any], itemByID: [String: (name: String, slug: String)]) -> MyMarketOrder? {
        guard let id = o["id"] as? String,
              let itemId = o["itemId"] as? String,
              let plat = intVal(o["platinum"]) else { return nil }
        let info = itemByID[itemId]
        return MyMarketOrder(id: id,
                             itemId: itemId,
                             itemName: info?.name ?? itemId,
                             itemSlug: info?.slug ?? itemId,
                             type: (o["type"] as? String) ?? "sell",
                             platinum: plat,
                             quantity: intVal(o["quantity"]) ?? 1,
                             perTrade: intVal(o["perTrade"]) ?? 1,
                             visible: (o["visible"] as? Bool) ?? true,
                             rank: intVal(o["rank"]),
                             subtype: o["subtype"] as? String,
                             updatedAt: (o["updatedAt"] as? String) ?? "")
    }

    private static func intVal(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(d) }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) }
        return nil
    }
}

// MARK: - Market Store (Live Top Orders + Authenticated Account Actions)

struct CachedMarketItem: Codable, Sendable {
    let id: String
    let slug: String
    let name: String
}

@MainActor
final class MarketStore: ObservableObject {
    static let shared = MarketStore()

    @Published private(set) var profile: MarketUserProfile?
    @Published private(set) var myOrders: [MyMarketOrder] = []
    @Published private(set) var authStatus: String = "Not signed in"
    @Published private(set) var isBusy = false
    /// Cached live WTS (lowest sell) & WTB (highest buy) quotes keyed by canonical item name (T-026 / T-027).
    @Published private(set) var liveQuotes: [String: LiveMarketQuote] = [:]
    @Published var oauthClientID: String {
        didSet { UserDefaults.standard.set(oauthClientID, forKey: "wfmOAuthClientID") }
    }

    private let secrets: SecretStorage
    private let baseURL = "https://api.warframe.market/v2"
    private var topCache: [String: TopOrdersResult] = [:]
    private let topCacheTTL: TimeInterval = 45
    private var itemBySlug: [String: CachedMarketItem] = [:]
    private var itemByID: [String: (name: String, slug: String)] = [:]
    private var pendingPKCE: OAuthPKCE.Challenge?

    private static let accessAccount = "access_token"
    private static let refreshAccount = "refresh_token"
    static let redirectURI = "reliclens://oauth/callback"

    init(secrets: SecretStorage = KeychainStore()) {
        self.secrets = secrets
        UserDefaults.standard.register(defaults: ["wfmOAuthClientID": ""])
        self._oauthClientID = Published(initialValue: UserDefaults.standard.string(forKey: "wfmOAuthClientID") ?? "")
    }

    var isSignedIn: Bool { profile != nil }

    func start() {
        loadCachedItems()
        if secrets.load(account: Self.accessAccount) != nil {
            Task { await restoreSession() }
        }
    }

    // MARK: Public Read (No Auth Required)

    func topOrders(for itemName: String, forceRefresh: Bool = false) async throws -> TopOrdersResult {
        let primarySlug = PriceRow.marketSlug(for: itemName)
        if !forceRefresh, let cached = topCache[primarySlug], Date().timeIntervalSince(cached.fetchedAt) < topCacheTTL {
            return cached
        }
        var candidates = [primarySlug]
        if primarySlug.hasSuffix("_blueprint") {
            candidates.append(String(primarySlug.dropLast("_blueprint".count)))
        } else if !primarySlug.hasSuffix("_set") {
            candidates.append(primarySlug + "_blueprint")
        }

        var lastError: Error?
        for slug in candidates {
            do {
                let data = try await request(path: "/orders/item/\(slug)/top", authenticated: false)
                let parsed = try MarketParser.parseTopOrders(data, slug: slug)
                topCache[primarySlug] = parsed
                topCache[slug] = parsed
                liveQuotes[itemName] = LiveMarketQuote(wts: parsed.sell.first?.platinum,
                                                       wtb: parsed.buy.first?.platinum,
                                                       fetchedAt: parsed.fetchedAt)
                // Let AlertStore evaluate live lowest sell price too if any alert watches this item.
                if let lowestSell = parsed.sell.first?.platinum {
                    AlertStore.shared.evaluateSingle(itemName: itemName, plat: Double(lowestSell))
                }
                return parsed
            } catch let err as MarketError where err.status == 404 {
                lastError = err
                continue
            }
        }
        throw lastError ?? MarketError("Couldn't find \(itemName) on warframe.market.")
    }

    func cachedQuote(for itemName: String) -> LiveMarketQuote? {
        if let q = liveQuotes[itemName], Date().timeIntervalSince(q.fetchedAt) < topCacheTTL {
            return q
        }
        let slug = PriceRow.marketSlug(for: itemName)
        if let c = topCache[slug], Date().timeIntervalSince(c.fetchedAt) < topCacheTTL {
            return LiveMarketQuote(wts: c.sell.first?.platinum, wtb: c.buy.first?.platinum, fetchedAt: c.fetchedAt)
        }
        return liveQuotes[itemName]
    }

    func fetchQuoteIfNeeded(for itemName: String, force: Bool = false) async {
        if !force, let q = liveQuotes[itemName], Date().timeIntervalSince(q.fetchedAt) < topCacheTTL {
            return
        }
        _ = try? await topOrders(for: itemName, forceRefresh: force)
    }

    /// True when a sell listing's quantity exceeds what the player currently owns in scanned inventory.
    nonisolated static func isOverListed(_ order: MyMarketOrder, ownedCount: Int) -> Bool {
        order.type == "sell" && order.quantity > max(0, ownedCount)
    }

    /// Summarises visible listed plat totals and flags sell orders whose quantity exceeds scanned inventory (T-026).
    nonisolated static func auditOrders(_ orders: [MyMarketOrder],
                                        inventoryHasData: Bool,
                                        ownedCount: (String) -> Int) -> OrderAuditSummary {
        var sellTotal = 0
        var buyTotal = 0
        var visSell = 0
        var visBuy = 0
        var hidden = 0
        var overListed = Set<String>()

        for o in orders {
            if o.visible {
                if o.type == "sell" {
                    visSell += 1
                    sellTotal += o.platinum * max(1, o.quantity)
                } else {
                    visBuy += 1
                    buyTotal += o.platinum * max(1, o.quantity)
                }
            } else {
                hidden += 1
            }
            if inventoryHasData && isOverListed(o, ownedCount: ownedCount(o.itemName)) {
                overListed.insert(o.id)
            }
        }
        return OrderAuditSummary(totalSellListedPlat: sellTotal,
                                 totalBuyListedPlat: buyTotal,
                                 visibleSellCount: visSell,
                                 visibleBuyCount: visBuy,
                                 hiddenCount: hidden,
                                 overListedOrderIDs: overListed)
    }

    func suggestListingPrice(for itemName: String) async -> (suggested: Int, lowestSell: Int?, highestBuy: Int?) {
        let top = try? await topOrders(for: itemName)
        let lowSell = top?.sell.first?.platinum
        let highBuy = top?.buy.first?.platinum
        let avg = DataStore.shared.priceMap[itemName]?.plat ?? DataStore.shared.items[itemName]?.plat
        let suggested = lowSell ?? avg.map { max(1, Int($0.rounded())) } ?? 10
        return (max(1, suggested), lowSell, highBuy)
    }

    // MARK: Item Catalogue Lookup

    private var itemCacheURL: URL {
        DataStore.appSupportDir.appendingPathComponent("wfm_items_catalog.json")
    }

    private func loadCachedItems() {
        guard let d = try? Data(contentsOf: itemCacheURL),
              let arr = try? JSONDecoder().decode([CachedMarketItem].self, from: d) else { return }
        applyCatalogue(arr)
    }

    private func applyCatalogue(_ arr: [CachedMarketItem]) {
        itemBySlug = Dictionary(uniqueKeysWithValues: arr.map { ($0.slug, $0) })
        itemByID = Dictionary(uniqueKeysWithValues: arr.map { ($0.id, ($0.name, $0.slug)) })
    }

    func ensureCatalogueLoaded() async throws {
        if !itemBySlug.isEmpty { return }
        let data = try await request(path: "/items", authenticated: false)
        let parsed = await Task.detached(priority: .utility) { () -> [CachedMarketItem] in
            guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let arr = root["data"] as? [[String: Any]] else { return [] }
            return arr.compactMap { o in
                guard let id = o["id"] as? String,
                      let slug = o["slug"] as? String else { return nil }
                let en = ((o["i18n"] as? [String: Any])?["en"] as? [String: Any])?["name"] as? String
                return CachedMarketItem(id: id, slug: slug, name: en ?? slug)
            }
        }.value
        guard !parsed.isEmpty else {
            throw MarketError("Couldn't download warframe.market's item catalogue.")
        }
        applyCatalogue(parsed)
        if let enc = try? JSONEncoder().encode(parsed) {
            try? enc.write(to: itemCacheURL, options: .atomic)
        }
    }

    // MARK: Authentication (OAuth2 PKCE + Keychain Token Fallback)

    func beginOAuthAuthorizeURL() -> URL? {
        let cid = oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else { return nil }
        let ch = OAuthPKCE.generate()
        pendingPKCE = ch
        return OAuthPKCE.authorizeURL(clientID: cid, redirectURI: Self.redirectURI, challenge: ch)
    }

    /// Called from the `reliclens://` callback; shows any failure in the Market tab.
    func finishOAuthCallback(code: String, state: String?) async {
        do { try await completeOAuth(code: code, state: state) }
        catch { authStatus = error.localizedDescription }
    }

    func completeOAuth(code: String, state: String?) async throws {
        guard let ch = pendingPKCE else {
            throw MarketError("No OAuth sign-in is in progress.")
        }
        guard let state, state == ch.state else {
            pendingPKCE = nil
            throw MarketError("This sign-in link didn't come from RelicLens. Please start sign-in again.")
        }
        let cid = oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "grant_type": "authorization_code",
            "client_id": cid,
            "code": code,
            "redirect_uri": Self.redirectURI,
            "code_verifier": ch.verifier
        ]
        isBusy = true
        defer { isBusy = false; pendingPKCE = nil }
        let data = try await request(path: "/oauth/token", method: "POST", jsonBody: body, authenticated: false)
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw MarketError("Invalid token response from warframe.market.")
        }
        let payload = (root["data"] as? [String: Any]) ?? root
        guard let access = (payload["access_token"] as? String) ?? (payload["accessToken"] as? String) else {
            throw MarketError("warframe.market didn't return an access token.")
        }
        _ = secrets.save(account: Self.accessAccount, secret: access)
        if let refresh = (payload["refresh_token"] as? String) ?? (payload["refreshToken"] as? String) {
            _ = secrets.save(account: Self.refreshAccount, secret: refresh)
        }
        await restoreSession()
    }

    /// Keychain-only token sign-in (fallback until OAuth client ID is issued; never stores passwords).
    func signInWithToken(_ rawToken: String) async throws {
        let cleaned = MarketParser.cleanPastedToken(rawToken)
        guard cleaned.count >= 16 else {
            throw MarketError("Paste a valid warframe.market JWT token (never your password).")
        }
        isBusy = true
        defer { isBusy = false }
        _ = secrets.save(account: Self.accessAccount, secret: cleaned)
        do {
            try await ensureCatalogueLoaded()
            let meData = try await request(path: "/me", authenticated: true)
            let prof = try MarketParser.parseProfile(meData)
            profile = prof
            authStatus = "Signed in as \(prof.ingameName)"
            // Share IGN with Engine if the user hasn't typed one manually yet.
            if (UserDefaults.standard.string(forKey: "playerIGN") ?? "").isEmpty {
                UserDefaults.standard.set(prof.ingameName, forKey: "playerIGN")
            }
            try await refreshMyOrders()
        } catch {
            secrets.delete(account: Self.accessAccount)
            profile = nil
            authStatus = "Sign-in failed"
            throw error
        }
    }

    func restoreSession() async {
        guard secrets.load(account: Self.accessAccount) != nil else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try? await ensureCatalogueLoaded()
            let meData = try await request(path: "/me", authenticated: true)
            let prof = try MarketParser.parseProfile(meData)
            profile = prof
            authStatus = "Signed in as \(prof.ingameName)"
            try? await refreshMyOrders()
        } catch let err as MarketError where err.status == 401 {
            secrets.delete(account: Self.accessAccount)
            secrets.delete(account: Self.refreshAccount)
            profile = nil
            authStatus = "Session expired — please sign in again"
        } catch {
            profile = nil
            authStatus = "Couldn't reach warframe.market — will retry when online"
        }
    }

    func signOut() async {
        if secrets.load(account: Self.accessAccount) != nil {
            _ = try? await request(path: "/oauth/revoke", method: "POST", authenticated: true)
        }
        secrets.delete(account: Self.accessAccount)
        secrets.delete(account: Self.refreshAccount)
        profile = nil
        myOrders = []
        authStatus = "Not signed in"
    }

    // MARK: Order Management (Consent & Explicit User Confirmation Only)

    func refreshMyOrders() async throws {
        guard isSignedIn else { return }
        try await ensureCatalogueLoaded()
        let data = try await request(path: "/orders/my", authenticated: true)
        myOrders = MarketParser.parseMyOrders(data, itemByID: itemByID)
            .sorted { ($0.type, $0.itemName) < ($1.type, $1.itemName) }
    }

    func createOrder(itemName: String, type: String = "sell", platinum: Int, quantity: Int,
                     perTrade: Int = 1, visible: Bool = true, rank: Int? = nil, subtype: String? = nil) async throws {
        guard isSignedIn else { throw MarketError("Sign in to warframe.market first.") }
        try await ensureCatalogueLoaded()
        let slug = PriceRow.marketSlug(for: itemName)
        guard let item = itemBySlug[slug] else {
            throw MarketError("Couldn't find \"\(itemName)\" in warframe.market's catalogue.")
        }
        var body: [String: Any] = [
            "itemId": item.id,
            "type": type,
            "platinum": max(1, platinum),
            "quantity": max(1, quantity),
            "perTrade": max(1, min(perTrade, quantity)),
            "visible": visible
        ]
        if let rank { body["rank"] = rank }
        if let subtype { body["subtype"] = subtype }

        isBusy = true
        defer { isBusy = false }
        let data = try await request(path: "/order", method: "POST", jsonBody: body, authenticated: true)
        if let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let obj = root["data"] as? [String: Any],
           let created = MarketParser.parseMySingleOrder(obj, itemByID: itemByID) {
            myOrders.removeAll { $0.id == created.id }
            myOrders.insert(created, at: 0)
        } else {
            try await refreshMyOrders()
        }
    }

    func updateOrder(id: String, platinum: Int, quantity: Int, visible: Bool) async throws {
        guard isSignedIn else { throw MarketError("Sign in to warframe.market first.") }
        let body: [String: Any] = [
            "platinum": max(1, platinum),
            "quantity": max(1, quantity),
            "visible": visible
        ]
        isBusy = true
        defer { isBusy = false }
        _ = try await request(path: "/order/\(id)", method: "PATCH", jsonBody: body, authenticated: true)
        if let idx = myOrders.firstIndex(where: { $0.id == id }) {
            myOrders[idx].platinum = max(1, platinum)
            myOrders[idx].quantity = max(1, quantity)
            myOrders[idx].visible = visible
        }
    }

    func deleteOrder(id: String) async throws {
        guard isSignedIn else { throw MarketError("Sign in to warframe.market first.") }
        isBusy = true
        defer { isBusy = false }
        _ = try await request(path: "/order/\(id)", method: "DELETE", authenticated: true)
        myOrders.removeAll { $0.id == id }
    }

    /// Adjusts an over-listed sell order to match scanned inventory (or hides it when 0 owned).
    /// Must only be called after explicit user confirmation.
    func syncOrderQuantityToOwned(id: String, ownedCount: Int) async throws {
        guard let existing = myOrders.first(where: { $0.id == id }) else { return }
        if ownedCount > 0 {
            try await updateOrder(id: id, platinum: existing.platinum, quantity: ownedCount, visible: existing.visible)
        } else {
            try await updateOrder(id: id, platinum: existing.platinum, quantity: existing.quantity, visible: false)
        }
    }

    /// Bulk show or hide orders. Must only be called after explicit user confirmation (Rule 4 / T-026).
    @discardableResult
    func setAllOrdersVisibility(visible: Bool) async throws -> Int {
        guard isSignedIn else { throw MarketError("Sign in to warframe.market first.") }
        let targets = myOrders.filter { $0.visible != visible }
        guard !targets.isEmpty else { return 0 }
        isBusy = true
        defer { isBusy = false }
        var changed = 0
        for o in targets {
            let body: [String: Any] = [
                "platinum": max(1, o.platinum),
                "quantity": max(1, o.quantity),
                "visible": visible
            ]
            _ = try await request(path: "/order/\(o.id)", method: "PATCH", jsonBody: body, authenticated: true)
            if let idx = myOrders.firstIndex(where: { $0.id == o.id }) {
                myOrders[idx].visible = visible
            }
            changed += 1
        }
        return changed
    }

    /// Bulk delete orders. Must only be called after explicit user confirmation (Rule 4 / T-026).
    @discardableResult
    func deleteOrders(ids: [String]) async throws -> Int {
        guard isSignedIn else { throw MarketError("Sign in to warframe.market first.") }
        let uniqueIDs = ids.filter { id in myOrders.contains(where: { $0.id == id }) }
        guard !uniqueIDs.isEmpty else { return 0 }
        isBusy = true
        defer { isBusy = false }
        var deleted = 0
        for id in uniqueIDs {
            _ = try await request(path: "/order/\(id)", method: "DELETE", authenticated: true)
            myOrders.removeAll { $0.id == id }
            deleted += 1
        }
        return deleted
    }

    /// True only when warframe.market said the `/close` endpoint doesn't exist or isn't allowed.
    nonisolated static func closeEndpointUnavailable(_ status: Int?) -> Bool {
        guard let status else { return false }
        return status == 404 || status == 405 || status == 501
    }

    /// Closes/decrements an order after the user explicitly confirms a sale.
    func confirmSaleOnOrder(id: String, soldQuantity: Int = 1) async throws {
        guard isSignedIn else { throw MarketError("Sign in to warframe.market first.") }
        guard let existing = myOrders.first(where: { $0.id == id }) else { return }
        let qty = max(1, min(soldQuantity, existing.quantity))
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await request(path: "/order/\(id)/close", method: "POST",
                                  jsonBody: ["quantity": qty], authenticated: true)
        } catch let err as MarketError where Self.closeEndpointUnavailable(err.status) {
            // `/close` isn't available for this token: decrement or delete instead. Any other
            // failure (timeout, 429, 5xx) may have closed the order already, so it's rethrown
            // rather than changing the listing a second time.
            let remaining = existing.quantity - qty
            if remaining > 0 {
                _ = try await request(path: "/order/\(id)", method: "PATCH",
                                      jsonBody: ["platinum": existing.platinum, "quantity": remaining, "visible": existing.visible],
                                      authenticated: true)
            } else {
                _ = try await request(path: "/order/\(id)", method: "DELETE", authenticated: true)
            }
        }
        try? await refreshMyOrders()
    }

    // MARK: Networking

    private func request(path: String, method: String = "GET",
                         jsonBody: [String: Any]? = nil, authenticated: Bool,
                         allowRefresh: Bool = true) async throws -> Data {
        guard let url = URL(string: baseURL + path) else {
            throw MarketError("Invalid warframe.market URL.")
        }
        await MarketRateLimiter.shared.acquire()

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        req.setValue(DataStore.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("pc", forHTTPHeaderField: "Platform")
        req.setValue("en", forHTTPHeaderField: "Language")
        req.setValue("true", forHTTPHeaderField: "Crossplay")

        if authenticated {
            guard let token = secrets.load(account: Self.accessAccount), !token.isEmpty else {
                throw MarketError("Not signed in to warframe.market.")
            }
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let jsonBody {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }

        let (data, resp) = try await URLSession.shared.data(for: req)
        let http = resp as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        await MarketRateLimiter.shared.recordStatus(code, retryAfterHeader: http?.value(forHTTPHeaderField: "Retry-After"))

        if code == 429 {
            throw MarketError("warframe.market rate limit reached. Backing off automatically — try again shortly.", status: code)
        }
        if code == 401 {
            if authenticated, allowRefresh, await refreshAccessToken() {
                return try await request(path: path, method: method, jsonBody: jsonBody,
                                         authenticated: true, allowRefresh: false)
            }
            throw MarketError("warframe.market rejected the token (401 Unauthorized). Sign in again.", status: code)
        }
        guard (200..<300).contains(code) else {
            if let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let err = root["error"] {
                throw MarketError("warframe.market error (\(code)): \(err)", status: code)
            }
            throw MarketError("warframe.market answered with HTTP \(code).", status: code)
        }
        return data
    }

    /// Swaps the stored OAuth refresh token for a new access token. Pasted tokens have no
    /// refresh token, so this does nothing for them.
    private func refreshAccessToken() async -> Bool {
        let cid = oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty, let refresh = secrets.load(account: Self.refreshAccount), !refresh.isEmpty else {
            return false
        }
        let body: [String: Any] = ["grant_type": "refresh_token", "client_id": cid, "refresh_token": refresh]
        guard let data = try? await request(path: "/oauth/token", method: "POST", jsonBody: body,
                                            authenticated: false, allowRefresh: false),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return false
        }
        let payload = (root["data"] as? [String: Any]) ?? root
        guard let access = (payload["access_token"] as? String) ?? (payload["accessToken"] as? String) else {
            return false
        }
        _ = secrets.save(account: Self.accessAccount, secret: access)
        if let newRefresh = (payload["refresh_token"] as? String) ?? (payload["refreshToken"] as? String) {
            _ = secrets.save(account: Self.refreshAccount, secret: newRefresh)
        }
        return true
    }
}

// MARK: - Price Alerts as Mac Notifications (T-006)

enum AlertDirection: String, Codable, CaseIterable, Identifiable, Sendable {
    case atLeast = "atLeast"
    case atMost = "atMost"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .atLeast: return "At least (sell alert)"
        case .atMost: return "At most (buy alert)"
        }
    }
    var symbol: String { self == .atLeast ? "≥" : "≤" }
}

struct PriceAlert: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var itemName: String
    var targetPlat: Double
    var direction: AlertDirection
    var enabled: Bool = true
    var isArmed: Bool = true
    var lastTriggeredAt: Date?
    var lastTriggeredPlat: Double?

    func matches(plat: Double) -> Bool {
        switch direction {
        case .atLeast: return plat >= targetPlat
        case .atMost: return plat > 0 && plat <= targetPlat
        }
    }
}

enum MacNotifier {
    static var isAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    static func requestPermissionIfNeeded() {
        guard isAppBundle else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(id: String, title: String, body: String) {
        guard isAppBundle else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}

@MainActor
final class AlertStore: ObservableObject {
    static let shared = AlertStore()

    @Published private(set) var alerts: [PriceAlert] = []
    private let fileURL: URL
    private let notifyHandler: ((String, String, String) -> Void)?

    init(fileURL: URL? = nil, notifyHandler: ((String, String, String) -> Void)? = nil) {
        self.fileURL = fileURL ?? DataStore.appSupportDir.appendingPathComponent("alerts.json")
        self.notifyHandler = notifyHandler
        load()
    }

    func start() {
        DataStore.shared.onPricesUpdated = { [weak self] pm in
            self?.evaluate(priceMap: pm)
        }
    }

    func add(itemName: String, targetPlat: Double, direction: AlertDirection) {
        let wasEmpty = alerts.isEmpty
        let alert = PriceAlert(itemName: itemName, targetPlat: max(1, targetPlat), direction: direction)
        alerts.insert(alert, at: 0)
        save()
        if wasEmpty {
            MacNotifier.requestPermissionIfNeeded()
        }
        // Check right away against cached prices if available.
        if let p = DataStore.shared.priceMap[itemName]?.plat ?? DataStore.shared.items[itemName]?.plat {
            evaluateSingle(itemName: itemName, plat: p)
        }
    }

    func toggle(id: UUID) {
        guard let idx = alerts.firstIndex(where: { $0.id == id }) else { return }
        alerts[idx].enabled.toggle()
        if alerts[idx].enabled { alerts[idx].isArmed = true }
        save()
    }

    func remove(id: UUID) {
        alerts.removeAll { $0.id == id }
        save()
    }

    /// Evaluates all alerts on a price feed refresh. Returns triggered alerts.
    @discardableResult
    func evaluate(priceMap: [String: (plat: Double, vol: Int)]) -> [PriceAlert] {
        var triggered: [PriceAlert] = []
        var changed = false
        for i in alerts.indices where alerts[i].enabled {
            guard let plat = priceMap[alerts[i].itemName]?.plat, plat > 0 else { continue }
            if alerts[i].matches(plat: plat) {
                if alerts[i].isArmed {
                    alerts[i].isArmed = false
                    alerts[i].lastTriggeredAt = Date()
                    alerts[i].lastTriggeredPlat = plat
                    triggered.append(alerts[i])
                    deliver(alerts[i], currentPlat: plat)
                    changed = true
                }
            } else if !alerts[i].isArmed {
                // Re-arm once price moves back outside the threshold.
                alerts[i].isArmed = true
                changed = true
            }
        }
        if changed { save() }
        return triggered
    }

    func evaluateSingle(itemName: String, plat: Double) {
        guard plat > 0 else { return }
        _ = evaluate(priceMap: [itemName: (plat, 0)])
    }

    private func deliver(_ alert: PriceAlert, currentPlat: Double) {
        let title = "RelicLens Price Alert"
        let body = "\(alert.itemName) is now \(fmtPlat(currentPlat)) (target \(alert.direction.symbol) \(fmtPlat(alert.targetPlat)))."
        if let notifyHandler {
            notifyHandler(alert.id.uuidString, title, body)
        } else {
            MacNotifier.post(id: "alert-\(alert.id.uuidString)", title: title, body: body)
        }
    }

    private func load() {
        guard let d = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([PriceAlert].self, from: d) else { return }
        alerts = decoded
    }

    private func save() {
        guard let d = try? JSONEncoder().encode(alerts) else { return }
        try? d.write(to: fileURL, options: .atomic)
    }
}
