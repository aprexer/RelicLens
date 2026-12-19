import Foundation
import AppKit
import Carbon.HIToolbox
import ImageIO
import UniformTypeIdentifiers

/// Watches Warframe's own log file (EE.log) for the line the game writes when the
/// fissure reward screen appears. Reading a text file is all it does.
@MainActor
final class LogWatcher {
    private var timer: Timer?
    private var url: URL?
    private var offset: UInt64 = 0
    private var partial = ""
    private var lastTrigger = Date.distantPast
    private var lastSearch = Date.distantPast
    private let onTrigger: () -> Void
    private let onStatus: (String, String) -> Void

    init(onTrigger: @escaping () -> Void, onStatus: @escaping (String, String) -> Void) {
        self.onTrigger = onTrigger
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
            for l in lines where l.contains("Pause countdown done") || l.contains("Got rewards") {
                if Date().timeIntervalSince(lastTrigger) > 6 {
                    lastTrigger = Date()
                    onTrigger()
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

/// Control-Option-R scans the screen on demand. Control-Option-O opens the control panel.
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
                if which == 2 {
                    ControlPanel.shared.toggle()
                } else {
                    Engine.shared.scan(auto: false)
                }
            }
            return noErr
        }, 1, &spec, nil, nil)
        add(key: kVK_ANSI_R, id: 1)
        add(key: kVK_ANSI_O, id: 2)
    }

    private static func add(key: Int, id: UInt32) {
        var ref: EventHotKeyRef?
        let hid = EventHotKeyID(signature: OSType(0x524C_4E53), id: id)
        RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), hid, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}

/// While the relic selection / Void Relics screen is open, keeps the relic labels up to date
/// (including when you scroll). It only looks when Warframe is the app in front, skips work
/// when the picture hasn't changed, and uses a quick low-cost read to check whether a relic
/// screen is open before doing a full read.
@MainActor
final class LiveScanner {
    static let shared = LiveScanner()

    private var loop: Task<Void, Never>?
    private var lastThumb: [UInt8] = []
    private(set) var active = false

    func start() {
        guard loop == nil else { return }
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                let s = Engine.shared.liveInterval
                try? await Task.sleep(nanoseconds: UInt64(max(0.8, s) * 1_000_000_000))
            }
        }
    }

    /// Forces a fresh read on the next tick (after a settings change).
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
        guard e.liveRelics, !e.isScanning, Engine.isWarframeFrontmost() else {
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
        let img = cap.image
        let hits: [RelicHit] = await Task.detached(priority: .utility) { () -> [RelicHit] in
            guard let probe = try? OCR.recognize(img, customWords: [], fullScreen: true, fast: true, maxWidth: 1800) else { return [] }
            let relicLines = probe.filter { $0.text.uppercased().contains("RELIC") }.count
            if relicLines < 2 { return [] }
            guard let lines = try? OCR.recognize(img, customWords: words, fullScreen: true, fast: false, maxWidth: 2600) else { return [] }
            return RelicMatcher.match(lines: lines, relicIDs: ids)
        }.value

        if hits.isEmpty {
            if active { clear() }
            return
        }
        let (grid, selected) = store.layout(hits: hits, mode: e.pickMode, protectVaulted: e.protectVaulted)
        if OverlayController.shared.mode == .rewards { return }   // don't cover a reward-screen overlay
        OverlayController.shared.showRelics(grid: grid, selected: selected, frame: cap.frame,
                                            showDetail: e.showDetailCard, seconds: nil)
        active = true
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
    @Published var watchStatus = "Starting…"
    @Published var logPathDisplay = "Not found yet"
    @Published var lastMatches: [RewardMatch] = []
    @Published var lastOCRText = ""
    @Published var lastScanSummary: String?
    @Published var lastScanInfo = "No scans yet"
    @Published var hasScreenAccess = CGPreflightScreenCaptureAccess()

    private(set) var isScanning = false
    private var watcher: LogWatcher?

    init() {
        let d = UserDefaults.standard
        d.register(defaults: ["autoScan": true, "overlaySeconds": 15.0, "liveRelics": true, "liveInterval": 2.0,
                              "pickMode": PickMode.cheap.rawValue, "protectVaulted": true, "showDetailCard": true])
        _autoScan = Published(initialValue: d.bool(forKey: "autoScan"))
        _overlaySeconds = Published(initialValue: d.double(forKey: "overlaySeconds"))
        _liveRelics = Published(initialValue: d.bool(forKey: "liveRelics"))
        _liveInterval = Published(initialValue: d.double(forKey: "liveInterval"))
        _pickMode = Published(initialValue: PickMode(rawValue: d.string(forKey: "pickMode") ?? "") ?? .cheap)
        _protectVaulted = Published(initialValue: d.bool(forKey: "protectVaulted"))
        _showDetailCard = Published(initialValue: d.bool(forKey: "showDetailCard"))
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
        restartWatcher()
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

    func scan(auto: Bool) {
        guard !isScanning else { return }
        isScanning = true
        Task { @MainActor in
            defer { self.isScanning = false }
            let tries = auto ? 4 : 1
            var lastErr: String?
            var lastCapture: CaptureResult?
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
                    let (lines, matches) = try await Task.detached(priority: .userInitiated) { () -> ([OCRLine], [RewardMatch]) in
                        let lines = try OCR.recognize(img, customWords: words)
                        return (lines, Matcher.match(lines: lines, index: index, items: items))
                    }.value

                    self.lastOCRText = lines
                        .map { String(format: "[x %.2f  y %.2f]  %@", Double($0.rect.midX), Double($0.rect.minY), $0.text) }
                        .joined(separator: "\n")
                    let f = DateFormatter()
                    f.timeStyle = .medium
                    self.lastScanInfo = "\(f.string(from: Date())) · \(cap.source) · \(lines.count) text lines · \(matches.count) rewards"
                    Debug.save(image: img, text: self.lastOCRText)

                    if !matches.isEmpty {
                        self.lastMatches = matches
                        self.lastScanSummary = "Last: " + matches.map { "\($0.item.name) (\(fmtPlat($0.item.plat)))" }.joined(separator: ", ")
                        OverlayController.shared.show(matches: matches, frame: cap.frame, seconds: overlaySeconds)
                        return
                    }
                } catch {
                    lastErr = error.localizedDescription
                    hasScreenAccess = CGPreflightScreenCaptureAccess()
                }
            }
            guard !auto else { return }

            // No reward cards on screen: look for relic names instead (relic selection
            // screen, Void Relics menu, relic tooltips) and label each one.
            if let cap = lastCapture {
                let store = DataStore.shared
                let words = store.customWords + RelicMatcher.eraWords
                let ids = Set(store.relicByID.keys)
                let img = cap.image
                do {
                    let (lines, hits) = try await Task.detached(priority: .userInitiated) { () -> ([OCRLine], [RelicHit]) in
                        let lines = try OCR.recognize(img, customWords: words, fullScreen: true)
                        return (lines, RelicMatcher.match(lines: lines, relicIDs: ids))
                    }.value
                    let (spots, selected) = store.layout(hits: hits, mode: self.pickMode, protectVaulted: self.protectVaulted)
                    self.lastOCRText = lines
                        .map { String(format: "[x %.2f  y %.2f]  %@", Double($0.rect.midX), Double($0.rect.minY), $0.text) }
                        .joined(separator: "\n")
                    let f = DateFormatter()
                    f.timeStyle = .medium
                    self.lastScanInfo = "\(f.string(from: Date())) · \(cap.source) · \(lines.count) text lines · \(spots.count) relics"
                    Debug.save(image: img, text: self.lastOCRText)
                    if !spots.isEmpty {
                        if let pick = spots.first(where: { $0.isPick }) {
                            self.lastScanSummary = "Last: \(pick.name) recommended (\(self.pickMode.short))"
                        }
                        OverlayController.shared.showRelics(grid: spots, selected: selected, frame: cap.frame,
                                                            showDetail: self.showDetailCard, seconds: overlaySeconds)
                        return
                    }
                } catch {
                    lastErr = error.localizedDescription
                }
            }

            let msg = lastErr.map { "RelicLens couldn't scan: \($0)" }
                ?? "RelicLens: no relic rewards or relic names found on screen"
            OverlayController.shared.showMessage(msg, seconds: 4)
        }
    }
}

/// Keeps a copy of the last screenshot and what was read from it, for troubleshooting.
enum Debug {
    /// Next to the app when it runs from its source folder; otherwise (a downloaded app in
    /// Applications) in ~/Library/Application Support/RelicLens/debug.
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
