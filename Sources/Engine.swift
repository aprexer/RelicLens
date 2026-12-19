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

/// Control-Option-R scans the screen on demand.
enum Hotkey {
    private static var ref: EventHotKeyRef?

    static func register() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            Task { @MainActor in Engine.shared.scan(auto: false) }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x524C_4E53), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_R), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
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
    @Published var watchStatus = "Starting…"
    @Published var logPathDisplay = "Not found yet"
    @Published var lastMatches: [RewardMatch] = []
    @Published var lastOCRText = ""
    @Published var lastScanSummary: String?
    @Published var lastScanInfo = "No scans yet"
    @Published var hasScreenAccess = CGPreflightScreenCaptureAccess()

    private var scanning = false
    private var watcher: LogWatcher?

    init() {
        let d = UserDefaults.standard
        d.register(defaults: ["autoScan": true, "overlaySeconds": 15.0])
        _autoScan = Published(initialValue: d.bool(forKey: "autoScan"))
        _overlaySeconds = Published(initialValue: d.double(forKey: "overlaySeconds"))
    }

    func start() {
        Hotkey.register()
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
        guard !scanning else { return }
        scanning = true
        Task { @MainActor in
            defer { self.scanning = false }
            let tries = auto ? 4 : 1
            var lastErr: String?
            for i in 0..<tries {
                if auto {
                    try? await Task.sleep(nanoseconds: i == 0 ? 1_500_000_000 : 1_200_000_000)
                }
                do {
                    let cap = try await Capturer.capture()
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
            if !auto {
                let msg = lastErr.map { "RelicLens couldn't scan: \($0)" }
                    ?? "RelicLens: no relic rewards found on screen"
                OverlayController.shared.showMessage(msg, seconds: 4)
            }
        }
    }
}

/// Keeps a copy of the last screenshot and what was read from it, for troubleshooting.
enum Debug {
    static var folder: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("debug")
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
