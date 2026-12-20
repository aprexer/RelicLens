// Settings (UserDefaults), LogWatcher (tails EE.log), Hotkey (Carbon: ⌃⌥R scan, ⌃⌥O panel),
// LiveScanner (automatic relic labels, passive currency & opt-in trade detection), and manual scans.

import Foundation
import AppKit
import Carbon.HIToolbox
import ImageIO
import UniformTypeIdentifiers

/// Watches Warframe's own log file (EE.log) for fissure reward screen open/close lines.
/// Reading a text file is all it does.
@MainActor
final class LogWatcher {
    private var timer: Timer?
    private var url: URL?
    private var offset: UInt64 = 0
    private var partial = ""
    private var lastTrigger = Date.distantPast
    private var lastCloseTrigger = Date.distantPast
    private var lastSearch = Date.distantPast
    private let onTrigger: () -> Void
    private let onRewardClosed: () -> Void
    private let onStatus: (String, String) -> Void

    init(onTrigger: @escaping () -> Void,
         onRewardClosed: @escaping () -> Void,
         onStatus: @escaping (String, String) -> Void) {
        self.onTrigger = onTrigger
        self.onRewardClosed = onRewardClosed
        self.onStatus = onStatus
    }

    func start() {
        attach()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func attach() {
        lastSearch = Date()
        if let u = Engine.findEELog() {
            url = u
            offset = fileSize(u)
            partial = ""
            onStatus(u.path, "Watching for reward screens")
        } else {
            url = nil
            onStatus("Not found", "EE.log not found yet (start Warframe once)")
        }
    }

    private func poll() {
        guard let u = url else {
            if Date().timeIntervalSince(lastSearch) > 20 { attach() }
            return
        }
        let size = fileSize(u)
        if size < offset {          // Warframe restarted and started a fresh log
            offset = 0
            partial = ""
        }
        guard size > offset, let h = try? FileHandle(forReadingFrom: u) else { return }
        defer { try? h.close() }
        do {
            try h.seek(toOffset: offset)
            let data = try h.read(upToCount: Int(min(size - offset, 8_000_000))) ?? Data()
            offset += UInt64(data.count)
            let text = partial + String(decoding: data, as: UTF8.self)
            var lines = text.components(separatedBy: "\n")
            partial = lines.removeLast()
            for l in lines {
                if l.contains("Pause countdown done") || l.contains("Got rewards") {
                    if Date().timeIntervalSince(lastTrigger) > 6 {
                        lastTrigger = Date()
                        onTrigger()
                    }
                } else if l.contains("Relic timer closed") || l.contains("MatchingService::EndSession") {
                    if Date().timeIntervalSince(lastCloseTrigger) > 4 {
                        lastCloseTrigger = Date()
                        onRewardClosed()
                    }
                }
            }
        } catch {
            return
        }
    }

    private func fileSize(_ u: URL) -> UInt64 {
        ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? NSNumber)?.uint64Value ?? 0
    }
}

/// Control-Option-R scans on demand. Control-Option-O toggles the panel. Control-Option-H toggles the top Status HUD.
enum Hotkey {
    private static var refs: [EventHotKeyRef?] = []

    static func register() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let which = hk.id
            Task { @MainActor in
                switch which {
                case 2: ControlPanel.shared.toggle()
                case 3: Engine.shared.toggleStatusHUD()
                default: Engine.shared.scan(auto: false)
                }
            }
            return noErr
        }, 1, &spec, nil, nil)
        add(key: kVK_ANSI_R, id: 1)
        add(key: kVK_ANSI_O, id: 2)
        add(key: kVK_ANSI_H, id: 3)
    }

    private static func add(key: Int, id: UInt32) {
        var ref: EventHotKeyRef?
        let hid = EventHotKeyID(signature: OSType(0x524C_4E53), id: id)
        RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), hid, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}

enum LiveSyncMode: Equatable {
    case off
    /// Reads `MAX RANK` (mastered) and `RANK N` (in-progress) directly under each item on
    /// Show Profile → Equipment while skipping grey unmastered tiles automatically in any sort order.
    case profileAuto
    /// Hands-free Prime Parts & Relics inventory sync as you scroll Equipment → Inventory → Prime Parts.
    case inventoryParts
}

/// While the relic selection / Void Relics screen is open, keeps the relic labels up to date
/// (including when you scroll), and drives hands-free Live Profile / Inventory Scroll Sync.
@MainActor
final class LiveScanner {
    static let shared = LiveScanner()

    private var loop: Task<Void, Never>?
    private var lastThumb: [UInt8] = []
    private var lastTradeLoggedAt: Date = .distantPast
    private(set) var active = false
    /// Last time Live Sync saw a changed screen with items on it.
    private var lastSyncActivity = Date()

    func markSyncActivity(_ now: Date = Date()) { lastSyncActivity = now }

    func start() {
        guard loop == nil else { return }
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                let syncOn = Engine.shared.liveSyncMode != .off
                let s = syncOn ? 1.1 : Engine.shared.liveInterval
                try? await Task.sleep(nanoseconds: UInt64(max(0.8, s) * 1_000_000_000))
            }
        }
    }

    func refresh() {
        lastThumb = []
    }

    private func clear() {
        OverlayController.shared.hideRelics()
        active = false
        lastThumb = []
    }

    private func tick() async {
        let e = Engine.shared
        let syncMode = e.liveSyncMode

        if syncMode != .off {
            if LiveSyncPolicy.shouldStop(lastActivity: lastSyncActivity, now: Date()) {
                e.liveSyncMode = .off
                e.liveSyncStatus = "Live Sync turned itself off after 5 minutes with nothing new to read."
                OverlayController.shared.showMessage("RelicLens: Live Sync turned off after 5 minutes idle", seconds: 4)
                return
            }
            guard !e.isScanning, Engine.isWarframeFrontmost() else { return }
            guard let cap = try? await Capturer.capture(windowOnly: true) else { return }
            let thumb = Thumb.make(cap.image)
            if !lastThumb.isEmpty && Thumb.diff(thumb, lastThumb) < 1.6 { return }
            lastThumb = thumb
            await runLiveSyncTick(mode: syncMode, cap: cap)
            return
        }

        guard (e.liveRelics || e.detectTrades), !e.isScanning, Engine.isWarframeFrontmost() else {
            if active { clear() }
            return
        }
        guard let cap = try? await Capturer.capture(windowOnly: true) else {
            if active { clear() }
            return
        }
        let thumb = Thumb.make(cap.image)
        if !lastThumb.isEmpty && Thumb.diff(thumb, lastThumb) < 2.0 { return }
        lastThumb = thumb

        let store = DataStore.shared
        let ids = Set(store.relicByID.keys)
        let words = store.customWords + RelicMatcher.eraWords
        let langs = e.gameLanguage.visionCodes
        let fullIdx = store.fullGridIndex
        let wantRelics = e.liveRelics
        let wantTrades = e.detectTrades
        let img = cap.image

        let result = await Task.detached(priority: .utility) { () -> (hits: [RelicHit], currency: CurrencyReading?, trade: DetectedTrade?) in
            guard let probe = try? OCR.recognize(img, customWords: [], fullScreen: true, fast: true, maxWidth: 1800, languages: langs) else {
                return ([], nil, nil)
            }
            let cur = CurrencyMatcher.parse(lines: probe)
            let relicLines = wantRelics ? probe.filter { RelicMatcher.containsProbeKeyword($0.text) }.count : 0
            let looksLikeTrade = wantTrades && probe.contains { $0.text.uppercased().contains("ACCEPT TRADE") }

            if relicLines < 2 && !looksLikeTrade {
                return ([], cur, nil)
            }
            guard let lines = try? OCR.recognize(img, customWords: words, fullScreen: true, fast: false, maxWidth: 2600, languages: langs) else {
                return ([], cur, nil)
            }
            let hits = relicLines >= 2 ? RelicMatcher.match(lines: lines, relicIDs: ids) : []
            let detectedTrade = looksLikeTrade ? TradeScreenMatcher.detect(lines: lines, index: fullIdx) : nil
            let accCur = CurrencyMatcher.parse(lines: lines) ?? cur
            return (hits, accCur, detectedTrade)
        }.value

        if e.trackCurrency, let cur = result.currency {
            TradeStore.shared.recordCurrency(cur)
        }

        if let tr = result.trade, tr.isConfirmationPrompt, Date().timeIntervalSince(lastTradeLoggedAt) > 25 {
            lastTradeLoggedAt = Date()
            e.handleDetectedTrade(tr, proofImage: img)
        }

        if result.hits.isEmpty {
            if active { clear() }
            return
        }

        // Passively record owned Void Relic counts from the left grid (`midX < 0.62`) so Missing Primes
        // always knows which relics you already own!
        let leftRelics = result.hits.filter { $0.rect.midX < 0.62 }
        if leftRelics.count >= 2 {
            var relicCounts: [String: Int] = [:]
            for h in leftRelics {
                relicCounts["\(h.relicID) Relic", default: 0] += max(1, h.count)
            }
            for (rName, c) in relicCounts {
                InventoryStore.shared.setCount(c, for: rName)
            }
        }

        let (grid, selected) = store.layout(hits: result.hits, mode: e.pickMode, protectVaulted: e.protectVaulted)
        if OverlayController.shared.mode == .rewards { return }
        let rec = e.buildRelicRecommendations(for: result.hits, store: store)
        OverlayController.shared.showRelics(grid: grid, selected: selected, frame: cap.frame,
                                            showDetail: e.showDetailCard,
                                            recommendations: rec.items,
                                            recommendationTitle: rec.title,
                                            recommendationSubtitle: rec.subtitle,
                                            seconds: nil)
        active = true
    }

    private func runLiveSyncTick(mode: LiveSyncMode, cap: CaptureResult) async {
        let e = Engine.shared
        let langs = e.gameLanguage.visionCodes
        let img = cap.image

        switch mode {
        case .off:
            return
        case .profileAuto:
            let foundry = FoundryStore.shared
            if foundry.catalogue.isEmpty {
                foundry.seedFromPrimeSets(DataStore.shared.sets)
            }
            let idx = foundry.equipmentIndex
            let parsed = await Task.detached(priority: .userInitiated) { () -> (lines: [OCRLine], items: [ScannedGridItem], header: ProfileHeaderReading?) in
                guard let lines = try? OCR.recognize(img, customWords: [], fullScreen: true, fast: false, maxWidth: 2600, languages: langs) else {
                    return ([], [], nil)
                }
                let header = ProfileInspector.parseHeader(lines: lines)
                let rawGrid = InventoryMatcher.matchGrid(lines: lines, index: idx)
                let enriched = ProfileInspector.enrichProfileMastery(items: rawGrid, lines: lines, image: img)
                return (lines, enriched, header)
            }.value

            if let h = parsed.header {
                foundry.applyProfileHeader(h)
            }
            if !parsed.items.isEmpty || parsed.header != nil { markSyncActivity() }
            let newlyAdded = foundry.applyProfileScan(parsed.items, markAllVisibleAsMastered: false)
            let masteredHere = parsed.items.filter(\.isMastered).count
            let skippedGrey = parsed.items.count - masteredHere
            let prog = foundry.progress(using: DataStore.shared)
            let countLabel: String
            if let target = foundry.profileCompletedCount, target > 0 {
                countLabel = "\(prog.masteredCount)/\(target) Mastered"
            } else {
                countLabel = "\(prog.masteredCount) Mastered"
            }
            e.liveSyncStatus = "\(countLabel) (\(prog.rankLabel)) · screen: \(masteredHere) MAX RANK, \(skippedGrey) grey skipped (+\(newlyAdded) new)"

        case .inventoryParts:
            let store = DataStore.shared
            let idx = store.fullGridIndex
            let words = store.customWords + RelicMatcher.eraWords
            let relicIDs = Set(store.relicByID.keys)
            let parsed = await Task.detached(priority: .userInitiated) { () -> (items: [ScannedGridItem], relics: [RelicHit]) in
                guard let lines = try? OCR.recognize(img, customWords: words, fullScreen: true, fast: false, maxWidth: 2600, languages: langs) else {
                    return ([], [])
                }
                let grid = InventoryMatcher.matchGrid(lines: lines, index: idx)
                let rels = RelicMatcher.match(lines: lines, relicIDs: relicIDs).filter { $0.rect.midX < 0.62 }
                return (grid, rels)
            }.value

            if !parsed.items.isEmpty || !parsed.relics.isEmpty { markSyncActivity() }
            if !parsed.items.isEmpty {
                InventoryStore.shared.applyScannedPage(parsed.items, replaceExisting: false)
            }
            if parsed.relics.count >= 2 {
                var relicCounts: [String: Int] = [:]
                for h in parsed.relics { relicCounts["\(h.relicID) Relic", default: 0] += max(1, h.count) }
                for (n, c) in relicCounts { InventoryStore.shared.setCount(c, for: n) }
            }
            let totals = InventoryStore.shared.totals(using: store)
            e.liveSyncStatus = "\(totals.distinctItems) items (~\(fmtPlat(totals.totalPlat))) · saw \(parsed.items.count + parsed.relics.count) tiles — scroll in Warframe"
        }
    }
}

@MainActor
final class Engine: ObservableObject {
    static let shared = Engine()

    @Published var autoScan: Bool {
        didSet { UserDefaults.standard.set(autoScan, forKey: "autoScan") }
    }
    @Published var overlaySeconds: Double {
        didSet { UserDefaults.standard.set(overlaySeconds, forKey: "overlaySeconds") }
    }
    @Published var liveRelics: Bool {
        didSet { UserDefaults.standard.set(liveRelics, forKey: "liveRelics"); LiveScanner.shared.refresh() }
    }
    @Published var liveInterval: Double {
        didSet { UserDefaults.standard.set(liveInterval, forKey: "liveInterval") }
    }
    @Published var pickMode: PickMode {
        didSet { UserDefaults.standard.set(pickMode.rawValue, forKey: "pickMode"); LiveScanner.shared.refresh() }
    }
    @Published var protectVaulted: Bool {
        didSet { UserDefaults.standard.set(protectVaulted, forKey: "protectVaulted"); LiveScanner.shared.refresh() }
    }
    @Published var showDetailCard: Bool {
        didSet { UserDefaults.standard.set(showDetailCard, forKey: "showDetailCard"); LiveScanner.shared.refresh() }
    }
    @Published var ducatPlatWarn: Double {
        didSet { UserDefaults.standard.set(ducatPlatWarn, forKey: "ducatPlatWarn") }
    }
    @Published var gameLanguage: GameLanguage {
        didSet {
            UserDefaults.standard.set(gameLanguage.rawValue, forKey: "gameLanguage")
            Task { await DataStore.shared.setLanguage(gameLanguage) }
            LiveScanner.shared.refresh()
        }
    }
    @Published var playerIGN: String {
        didSet { UserDefaults.standard.set(playerIGN, forKey: "playerIGN") }
    }
    @Published var countPickedRewards: Bool {
        didSet { UserDefaults.standard.set(countPickedRewards, forKey: "countPickedRewards") }
    }
    @Published var autoAddPickedToInventory: Bool {
        didSet { UserDefaults.standard.set(autoAddPickedToInventory, forKey: "autoAddPickedToInventory") }
    }
    @Published var trackCurrency: Bool {
        didSet { UserDefaults.standard.set(trackCurrency, forKey: "trackCurrency") }
    }
    @Published var detectTrades: Bool {
        didSet { UserDefaults.standard.set(detectTrades, forKey: "detectTrades") }
    }
    @Published var keepTradeProofs: Bool {
        didSet { UserDefaults.standard.set(keepTradeProofs, forKey: "keepTradeProofs") }
    }
    @Published var tradeProofRetentionDays: Int {
        didSet {
            UserDefaults.standard.set(tradeProofRetentionDays, forKey: "tradeProofRetentionDays")
            TradeStore.shared.pruneExpiredProofs(retentionDays: tradeProofRetentionDays)
        }
    }

    @Published var showStatusHUD: Bool {
        didSet {
            UserDefaults.standard.set(showStatusHUD, forKey: "showStatusHUD")
            StatusHUDController.shared.updateVisibility()
        }
    }
    @Published var showRelicRecommendations: Bool {
        didSet { UserDefaults.standard.set(showRelicRecommendations, forKey: "showRelicRecommendations"); LiveScanner.shared.refresh() }
    }
    @Published var plannerSort: RelicPlannerSort {
        didSet { UserDefaults.standard.set(plannerSort.rawValue, forKey: "plannerSort"); LiveScanner.shared.refresh() }
    }
    @Published var plannerRefinement: Refinement {
        didSet { UserDefaults.standard.set(plannerRefinement.rawValue, forKey: "plannerRefinement"); LiveScanner.shared.refresh() }
    }
    @Published var plannerSquad: Int {
        didSet {
            let clamped = max(1, min(4, plannerSquad))
            if clamped != plannerSquad { plannerSquad = clamped; return }
            UserDefaults.standard.set(clamped, forKey: "plannerSquad")
            LiveScanner.shared.refresh()
        }
    }

    @Published var watchStatus = "Starting…"
    @Published var logPathDisplay = "Not found yet"
    @Published var lastMatches: [RewardMatch] = []
    @Published var lastOCRText = ""
    @Published var lastScanSummary: String?
    @Published var lastScanInfo = "No scans yet"
    @Published var hasScreenAccess = CGPreflightScreenCaptureAccess()
    @Published var liveSyncMode: LiveSyncMode = .off {
        didSet {
            LiveScanner.shared.refresh()
            LiveScanner.shared.markSyncActivity()
            if liveSyncMode == .off {
                liveSyncStatus = ""
            } else {
                liveSyncStatus = "Ready — switch to Warframe and scroll slowly"
            }
            StatusHUDController.shared.updateVisibility()
        }
    }
    @Published var liveSyncStatus: String = ""

    @Published private(set) var isScanning = false
    private var watcher: LogWatcher?
    private var activeFissureRewards: [RewardMatch] = []
    private var lastPickedCandidate: (item: RewardItem, note: String)?
    private var pickPollTask: Task<Void, Never>?

    init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "autoScan": true,
            "overlaySeconds": 15.0,
            "liveRelics": true,
            "liveInterval": 2.0,
            "pickMode": PickMode.cheap.rawValue,
            "protectVaulted": true,
            "showDetailCard": true,
            "showStatusHUD": true,
            "showRelicRecommendations": true,
            "plannerSort": RelicPlannerSort.platProfit.rawValue,
            "plannerRefinement": Refinement.radiant.rawValue,
            "plannerSquad": 4,
            "ducatPlatWarn": 25.0,
            "gameLanguage": GameLanguage.en.rawValue,
            "playerIGN": "",
            "countPickedRewards": false,
            "autoAddPickedToInventory": false,
            "trackCurrency": true,
            "detectTrades": false,
            "keepTradeProofs": false,
            "tradeProofRetentionDays": 14
        ])
        _autoScan = Published(initialValue: d.bool(forKey: "autoScan"))
        _overlaySeconds = Published(initialValue: d.double(forKey: "overlaySeconds"))
        _liveRelics = Published(initialValue: d.bool(forKey: "liveRelics"))
        _liveInterval = Published(initialValue: d.double(forKey: "liveInterval"))
        _pickMode = Published(initialValue: PickMode(rawValue: d.string(forKey: "pickMode") ?? "") ?? .cheap)
        _protectVaulted = Published(initialValue: d.bool(forKey: "protectVaulted"))
        _showDetailCard = Published(initialValue: d.bool(forKey: "showDetailCard"))
        _showStatusHUD = Published(initialValue: d.bool(forKey: "showStatusHUD"))
        _showRelicRecommendations = Published(initialValue: d.bool(forKey: "showRelicRecommendations"))
        _plannerSort = Published(initialValue: RelicPlannerSort(rawValue: d.string(forKey: "plannerSort") ?? "") ?? .platProfit)
        _plannerRefinement = Published(initialValue: Refinement(rawValue: d.string(forKey: "plannerRefinement") ?? "") ?? .radiant)
        _plannerSquad = Published(initialValue: max(1, min(4, d.integer(forKey: "plannerSquad"))))
        _ducatPlatWarn = Published(initialValue: d.double(forKey: "ducatPlatWarn"))
        _gameLanguage = Published(initialValue: GameLanguage(rawValue: d.string(forKey: "gameLanguage") ?? "") ?? .en)
        _playerIGN = Published(initialValue: d.string(forKey: "playerIGN") ?? "")
        _countPickedRewards = Published(initialValue: d.bool(forKey: "countPickedRewards"))
        _autoAddPickedToInventory = Published(initialValue: d.bool(forKey: "autoAddPickedToInventory"))
        _trackCurrency = Published(initialValue: d.bool(forKey: "trackCurrency"))
        _detectTrades = Published(initialValue: d.bool(forKey: "detectTrades"))
        _keepTradeProofs = Published(initialValue: d.bool(forKey: "keepTradeProofs"))
        _tradeProofRetentionDays = Published(initialValue: max(1, d.integer(forKey: "tradeProofRetentionDays")))
    }

    /// Builds the ranked owned-relic recommendation list (T-024) for the current relic screen
    /// using the Relic Planner's active sort, refinement, and squad settings.
    func buildRelicRecommendations(for hits: [RelicHit], store: DataStore)
        -> (items: [RelicRecommendationItem], title: String, subtitle: String) {
        guard showRelicRecommendations else { return ([], "", "") }
        let leftHits = hits.filter { $0.rect.midX < 0.62 }
        let era = RelicPlanner.detectEra(from: leftHits.isEmpty ? hits : leftHits)
        let visibleIDs = Set((leftHits.isEmpty ? hits : leftHits).map(\.relicID))
        let ctx = liveRelicPlannerContext(store)
        let items = RelicPlanner.recommendations(relics: store.relics,
                                                 era: era,
                                                 visibleIDs: visibleIDs,
                                                 sort: plannerSort,
                                                 ref: plannerRefinement,
                                                 squad: plannerSquad,
                                                 limit: 7,
                                                 ctx: ctx)
        guard !items.isEmpty else { return ([], "", "") }
        let title = era.map { "TOP OWNED \($0.uppercased()) RELICS" } ?? "TOP OWNED RELICS"
        let subtitle = "\(plannerSort.rawValue) · \(plannerRefinement.label) · Squad \(plannerSquad)"
        return (items, title, subtitle)
    }

    func toggleStatusHUD() {
        showStatusHUD.toggle()
        if !showStatusHUD && liveSyncMode == .off {
            OverlayController.shared.showMessage("Status HUD hidden — press ⌃⌥H to show it again", seconds: 2.2)
        }
    }

    static func isWarframeFrontmost() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return true }
        let name = (app.localizedName ?? "").lowercased()
        let bundle = (app.bundleIdentifier ?? "").lowercased()
        return name.contains("warframe") || name.contains("wine") || bundle.contains("codeweavers")
    }

    func start() {
        Hotkey.register()
        LiveScanner.shared.start()
        StatusHUDController.shared.start()
        restartWatcher()
        TradeStore.shared.pruneExpiredProofs(retentionDays: tradeProofRetentionDays)
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        }
        hasScreenAccess = CGPreflightScreenCaptureAccess()
    }

    func restartWatcher() {
        watcher?.stop()
        let w = LogWatcher(onTrigger: { [weak self] in
            guard let self, self.autoScan else { return }
            self.scan(auto: true)
        }, onRewardClosed: { [weak self] in
            self?.commitPickedFissureReward()
        }, onStatus: { [weak self] path, status in
            self?.logPathDisplay = path
            self?.watchStatus = status
        })
        w.start()
        watcher = w
    }

    func requestScreenAccess() {
        CGRequestScreenCaptureAccess()
        hasScreenAccess = CGPreflightScreenCaptureAccess()
    }

    func openPrivacySettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(u)
        }
    }

    nonisolated static func findEELog() -> URL? {
        let fm = FileManager.default
        let bottles = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CrossOver/Bottles")
        guard let names = try? fm.contentsOfDirectory(atPath: bottles.path) else { return nil }
        var best: (URL, Date)?
        for b in names {
            let users = bottles.appendingPathComponent(b).appendingPathComponent("drive_c/users")
            for u in (try? fm.contentsOfDirectory(atPath: users.path)) ?? [] {
                let p = users.appendingPathComponent(u).appendingPathComponent("AppData/Local/Warframe/EE.log")
                guard let attrs = try? fm.attributesOfItem(atPath: p.path),
                      let d = attrs[.modificationDate] as? Date else { continue }
                if best == nil || d > best!.1 { best = (p, d) }
            }
        }
        return best?.0
    }

    // MARK: Picked Fissure Reward Tracking (T-009)

    private func startPickPolling(matches: [RewardMatch], initialLines: [OCRLine]) {
        pickPollTask?.cancel()
        activeFissureRewards = matches
        lastPickedCandidate = nil
        guard countPickedRewards, !matches.isEmpty else { return }

        let effectiveIGN = playerIGN.isEmpty ? MarketStore.shared.profile?.ingameName : playerIGN
        if let picked = RewardPickMatcher.detectPicked(lines: initialLines, matches: matches, playerIGN: effectiveIGN) {
            lastPickedCandidate = (picked.item, matches.count == 1 ? "Solo reward" : "Matched IGN")
        }

        // Re-check a couple of times during the countdown after the player clicks a card.
        let langs = gameLanguage.visionCodes
        pickPollTask = Task { @MainActor [weak self] in
            for delay in [4.5, 8.5] {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                if Task.isCancelled { return }
                guard let self, !self.activeFissureRewards.isEmpty,
                      let cap = try? await Capturer.capture(windowOnly: true) else { continue }
                let img = cap.image
                let lines = try? await Task.detached(priority: .utility) {
                    try OCR.recognize(img, customWords: [], fullScreen: false, fast: false, maxWidth: 2200, languages: langs)
                }.value
                if let lines, let picked = RewardPickMatcher.detectPicked(lines: lines, matches: self.activeFissureRewards, playerIGN: effectiveIGN) {
                    self.lastPickedCandidate = (picked.item, self.activeFissureRewards.count == 1 ? "Solo reward" : "Matched IGN")
                }
            }
        }
    }

    private func commitPickedFissureReward() {
        pickPollTask?.cancel()
        defer {
            activeFissureRewards = []
            lastPickedCandidate = nil
        }
        guard countPickedRewards, !activeFissureRewards.isEmpty else { return }
        if let cand = lastPickedCandidate {
            InventoryStore.shared.recordFissurePick(item: cand.item,
                                                    autoAdd: autoAddPickedToInventory,
                                                    sourceNote: cand.note)
        } else if let bestID = DataStore.bestRewardID(matches: activeFissureRewards, mode: pickMode),
                  let best = activeFissureRewards.first(where: { $0.id == bestID }) {
            // When IGN wasn't matched on screen, record as estimated best pick without auto-incrementing inventory.
            InventoryStore.shared.recordFissurePick(item: best.item,
                                                    autoAdd: false,
                                                    sourceNote: "Estimated (set IGN to verify)")
        }
    }

    /// The confirmation screen appears before the trade completes (either side can still
    /// cancel), so the trade is only held here. TradeStore records it once the platinum
    /// counter confirms it, or the user confirms it in the Trades tab.
    func handleDetectedTrade(_ tr: DetectedTrade, proofImage: CGImage?) {
        TradeStore.shared.stageDetectedTrade(partner: tr.partner ?? "Unknown",
                                             itemsGiven: tr.itemsOffered,
                                             platGiven: tr.platOffered,
                                             itemsReceived: tr.itemsReceived,
                                             platReceived: tr.platReceived,
                                             proofImage: proofImage,
                                             keepProof: keepTradeProofs)
    }

    // MARK: Explicit Screen Scans (Inventory, Profile Mastery, Rivens, Trades)

    func scanInventoryPage(replaceExisting: Bool = false) {
        guard !isScanning else { return }
        isScanning = true
        Task { @MainActor in
            defer { self.isScanning = false }
            do {
                let cap = try await Capturer.capture()
                let store = DataStore.shared
                let idx = store.fullGridIndex
                let words = store.customWords
                let langs = self.gameLanguage.visionCodes
                let img = cap.image
                let (lines, scanned) = try await Task.detached(priority: .userInitiated) {
                    let lines = try OCR.recognize(img, customWords: words, fullScreen: true, languages: langs)
                    return (lines, InventoryMatcher.matchGrid(lines: lines, index: idx))
                }.value
                recordDebug(lines: lines, cap: cap, label: "\(scanned.count) inventory tiles")
                if self.trackCurrency, let cur = CurrencyMatcher.parse(lines: lines) {
                    TradeStore.shared.recordCurrency(cur)
                }
                if !scanned.isEmpty {
                    InventoryStore.shared.applyScannedPage(scanned, replaceExisting: replaceExisting)
                    let totalUnits = scanned.reduce(0) { $0 + $1.count }
                    self.lastScanSummary = "Inventory page: \(scanned.count) items (\(totalUnits) units)"
                    OverlayController.shared.showMessage("RelicLens: scanned \(scanned.count) inventory items (\(totalUnits) total units)", seconds: 4)
                } else {
                    OverlayController.shared.showMessage("RelicLens: no matching Prime items found on screen", seconds: 4)
                }
            } catch {
                hasScreenAccess = CGPreflightScreenCaptureAccess()
                OverlayController.shared.showMessage("RelicLens couldn't scan inventory: \(error.localizedDescription)", seconds: 4)
            }
        }
    }

    func scanProfileMasteryPage(markAllVisible: Bool = false) {
        guard !isScanning else { return }
        isScanning = true
        Task { @MainActor in
            defer { self.isScanning = false }
            do {
                let cap = try await Capturer.capture()
                let foundry = FoundryStore.shared
                if foundry.catalogue.isEmpty {
                    foundry.seedFromPrimeSets(DataStore.shared.sets)
                }
                let idx = foundry.equipmentIndex
                let langs = self.gameLanguage.visionCodes
                let img = cap.image
                let (lines, scanned, header) = try await Task.detached(priority: .userInitiated) {
                    let lines = try OCR.recognize(img, customWords: [], fullScreen: true, languages: langs)
                    let hdr = ProfileInspector.parseHeader(lines: lines)
                    let raw = InventoryMatcher.matchGrid(lines: lines, index: idx)
                    let enriched = ProfileInspector.enrichProfileMastery(items: raw, lines: lines, image: img)
                    return (lines, enriched, hdr)
                }.value
                recordDebug(lines: lines, cap: cap, label: "\(scanned.count) profile tiles")
                if let header {
                    foundry.applyProfileHeader(header)
                }
                let added = foundry.applyProfileScan(scanned, markAllVisibleAsMastered: markAllVisible)
                OverlayController.shared.showMessage("RelicLens: saw \(scanned.count) equipment tiles (+\(added) newly marked mastered)", seconds: 4)
            } catch {
                hasScreenAccess = CGPreflightScreenCaptureAccess()
                OverlayController.shared.showMessage("RelicLens couldn't scan profile: \(error.localizedDescription)", seconds: 4)
            }
        }
    }

    func scanRivenScreen() {
        guard !isScanning else { return }
        isScanning = true
        Task { @MainActor in
            defer { self.isScanning = false }
            do {
                await RivenStore.shared.refreshCataloguesIfNeeded()
                let cap = try await Capturer.capture()
                let weapons = RivenStore.shared.weapons
                let attrs = RivenStore.shared.attributes
                let langs = self.gameLanguage.visionCodes
                let img = cap.image
                let (lines, parsed) = try await Task.detached(priority: .userInitiated) {
                    let lines = try OCR.recognize(img, customWords: weapons.map(\.name), fullScreen: true, languages: langs)
                    return (lines, RivenMatcher.parse(lines: lines, weapons: weapons, attributes: attrs))
                }.value
                recordDebug(lines: lines, cap: cap, label: parsed == nil ? "0 rivens" : "riven matched")
                if let parsed {
                    await RivenStore.shared.evaluateScanned(parsed)
                    if let g1 = RivenStore.shared.lastPrimaryGrade {
                        OverlayController.shared.showRiven(primary: g1,
                                                           candidate: RivenStore.shared.lastCandidateGrade,
                                                           valuation: RivenStore.shared.lastValuation,
                                                           frame: cap.frame,
                                                           seconds: overlaySeconds)
                        self.lastScanSummary = "Riven: \(g1.weaponName) (\(g1.overallGrade))"
                    }
                } else {
                    OverlayController.shared.showMessage("RelicLens: no Riven stats recognised on screen", seconds: 4)
                }
            } catch {
                hasScreenAccess = CGPreflightScreenCaptureAccess()
                OverlayController.shared.showMessage("RelicLens couldn't scan riven: \(error.localizedDescription)", seconds: 4)
            }
        }
    }

    // MARK: Primary Scan (⌃⌥R or Auto Fissure Trigger)

    func scan(auto: Bool) {
        guard !isScanning else { return }
        isScanning = true
        Task { @MainActor in
            defer { self.isScanning = false }
            let tries = auto ? 4 : 1
            var lastErr: String?
            var lastCapture: CaptureResult?
            let langs = self.gameLanguage.visionCodes

            for i in 0..<tries {
                if auto {
                    try? await Task.sleep(nanoseconds: i == 0 ? 1_500_000_000 : 1_200_000_000)
                }
                do {
                    let cap = try await Capturer.capture()
                    lastCapture = cap
                    let store = DataStore.shared
                    let index = store.matchIndex
                    let words = store.customWords
                    let items = store.items
                    let img = cap.image
                    let aspect = img.height > 0 ? CGFloat(img.width) / CGFloat(img.height) : 1.6
                    let (lines, matches) = try await Task.detached(priority: .userInitiated) { () -> ([OCRLine], [RewardMatch]) in
                        let lines = try OCR.recognize(img, customWords: words, languages: langs)
                        return (lines, Matcher.match(lines: lines, index: index, items: items, aspectRatio: aspect))
                    }.value

                    recordDebug(lines: lines, cap: cap, label: "\(matches.count) rewards")

                    if !matches.isEmpty {
                        self.lastMatches = matches
                        self.lastScanSummary = "Last: " + matches.map { "\($0.item.name) (\(fmtPlat($0.item.plat)))" }.joined(separator: ", ")
                        OverlayController.shared.show(matches: matches,
                                                      mode: self.pickMode,
                                                      ducatPlatWarn: self.ducatPlatWarn,
                                                      frame: cap.frame,
                                                      seconds: overlaySeconds)
                        startPickPolling(matches: matches, initialLines: lines)
                        return
                    }
                } catch {
                    lastErr = error.localizedDescription
                    hasScreenAccess = CGPreflightScreenCaptureAccess()
                }
            }
            guard !auto else { return }

            // Manual scan fallbacks: Relic screen → Riven card/reroll → Trade confirmation → Inventory grid.
            if let cap = lastCapture {
                let store = DataStore.shared
                let words = store.customWords + RelicMatcher.eraWords
                let ids = Set(store.relicByID.keys)
                let fullIdx = store.fullGridIndex
                let rWeapons = RivenStore.shared.weapons
                let rAttrs = RivenStore.shared.attributes
                let img = cap.image
                do {
                    let lines = try await Task.detached(priority: .userInitiated) {
                        try OCR.recognize(img, customWords: words, fullScreen: true, languages: langs)
                    }.value

                    if self.trackCurrency, let cur = CurrencyMatcher.parse(lines: lines) {
                        TradeStore.shared.recordCurrency(cur)
                    }

                    let hits = RelicMatcher.match(lines: lines, relicIDs: ids)
                    let (spots, selected) = store.layout(hits: hits, mode: self.pickMode, protectVaulted: self.protectVaulted)
                    if !spots.isEmpty {
                        recordDebug(lines: lines, cap: cap, label: "\(spots.count) relics")
                        if let pick = spots.first(where: { $0.isPick }) {
                            self.lastScanSummary = "Last: \(pick.name) recommended (\(self.pickMode.short))"
                        }
                        let rec = buildRelicRecommendations(for: hits, store: store)
                        OverlayController.shared.showRelics(grid: spots, selected: selected, frame: cap.frame,
                                                            showDetail: self.showDetailCard,
                                                            recommendations: rec.items,
                                                            recommendationTitle: rec.title,
                                                            recommendationSubtitle: rec.subtitle,
                                                            seconds: overlaySeconds)
                        return
                    }

                    if !rWeapons.isEmpty, let riven = RivenMatcher.parse(lines: lines, weapons: rWeapons, attributes: rAttrs) {
                        recordDebug(lines: lines, cap: cap, label: "riven")
                        await RivenStore.shared.evaluateScanned(riven)
                        if let g1 = RivenStore.shared.lastPrimaryGrade {
                            OverlayController.shared.showRiven(primary: g1,
                                                               candidate: RivenStore.shared.lastCandidateGrade,
                                                               valuation: RivenStore.shared.lastValuation,
                                                               frame: cap.frame,
                                                               seconds: overlaySeconds)
                            self.lastScanSummary = "Last: \(g1.weaponName) Riven (\(g1.overallGrade))"
                            return
                        }
                    }

                    if let trade = TradeScreenMatcher.detect(lines: lines, index: fullIdx) {
                        recordDebug(lines: lines, cap: cap, label: "trade")
                        handleDetectedTrade(trade, proofImage: img)
                        OverlayController.shared.showMessage("RelicLens: staged trade (\(trade.platReceived)p in / \(trade.platOffered)p out) — confirm in Trades & Stats", seconds: 4)
                        return
                    }

                    let invScanned = InventoryMatcher.matchGrid(lines: lines, index: fullIdx)
                    if invScanned.count >= 2 {
                        recordDebug(lines: lines, cap: cap, label: "\(invScanned.count) inventory items")
                        InventoryStore.shared.applyScannedPage(invScanned, replaceExisting: false)
                        OverlayController.shared.showMessage("RelicLens: merged \(invScanned.count) inventory items from screen", seconds: 4)
                        return
                    }

                    recordDebug(lines: lines, cap: cap, label: "no match")
                } catch {
                    lastErr = error.localizedDescription
                }
            }

            let msg = lastErr.map { "RelicLens couldn't scan: \($0)" }
                ?? "RelicLens: no relic rewards, relics, rivens or inventory items found on screen"
            OverlayController.shared.showMessage(msg, seconds: 4)
        }
    }

    private func recordDebug(lines: [OCRLine], cap: CaptureResult, label: String) {
        self.lastOCRText = lines
            .map { String(format: "[x %.2f  y %.2f]  %@", Double($0.rect.midX), Double($0.rect.minY), $0.text) }
            .joined(separator: "\n")
        let f = DateFormatter()
        f.timeStyle = .medium
        self.lastScanInfo = "\(f.string(from: Date())) · \(cap.source) · \(lines.count) text lines · \(label)"
        Debug.save(image: cap.image, text: self.lastOCRText)
    }
}

/// Keeps a copy of the last screenshot and what was read from it, for troubleshooting.
enum Debug {
    static var folder: URL {
        let dir = Bundle.main.bundleURL.deletingLastPathComponent()
        if UpdateInstaller.isSourceFolder(dir) { return dir.appendingPathComponent("debug") }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/RelicLens/debug")
    }

    static func save(image: CGImage, text: String) {
        let dir = folder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? text.write(to: dir.appendingPathComponent("last_scan.txt"), atomically: true, encoding: .utf8)
        let url = dir.appendingPathComponent("last_scan.png") as CFURL
        if let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
        }
    }
}
