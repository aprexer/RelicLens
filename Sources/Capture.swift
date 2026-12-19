import Foundation
import AppKit
import ScreenCaptureKit

struct CaptureResult {
    let image: CGImage
    /// Frame of what was captured, in global screen points with a TOP-LEFT origin
    /// (the coordinate space ScreenCaptureKit uses).
    let frame: CGRect
    let source: String
}

enum CaptureError: LocalizedError {
    case noDisplay
    case noWarframeWindow
    var errorDescription: String? {
        switch self {
        case .noDisplay: return "No display found to capture"
        case .noWarframeWindow: return "Warframe window not found"
        }
    }
}

/// Takes a screenshot of the Warframe window (falls back to the whole main display).
/// This is the same thing the macOS screenshot tool does: it only reads pixels.
@MainActor
enum Capturer {
    private static let browserNames = ["chrome", "safari", "firefox", "edge", "arc", "brave", "opera", "claude", "discord"]

    static func capture(windowOnly: Bool = false) async throws -> CaptureResult {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let me = Bundle.main.bundleIdentifier

        let candidates = content.windows.filter { w in
            let title = (w.title ?? "").lowercased()
            let app = (w.owningApplication?.applicationName ?? "").lowercased()
            return title.contains("warframe")
                && !browserNames.contains(where: { app.contains($0) })
                && w.owningApplication?.bundleIdentifier != me
                && w.frame.width >= 640 && w.frame.height >= 360
        }
        let exact = candidates.filter { ($0.title ?? "") == "Warframe" }
        let pool = exact.isEmpty ? candidates : exact

        if let win = pool.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
            let scale = scaleFactor(for: win.frame)
            let cfg = SCStreamConfiguration()
            cfg.width = Int(win.frame.width * scale)
            cfg.height = Int(win.frame.height * scale)
            cfg.showsCursor = false
            let filter = SCContentFilter(desktopIndependentWindow: win)
            let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            return CaptureResult(image: img, frame: win.frame, source: "Warframe window")
        }
        if windowOnly { throw CaptureError.noWarframeWindow }

        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else {
            throw CaptureError.noDisplay
        }
        let mine = content.applications.filter { $0.bundleIdentifier == me }
        let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
        let scale = scaleFactor(for: display.frame)
        let cfg = SCStreamConfiguration()
        cfg.width = Int(CGFloat(display.width) * scale)
        cfg.height = Int(CGFloat(display.height) * scale)
        cfg.showsCursor = false
        let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        return CaptureResult(image: img, frame: display.frame, source: "whole screen")
    }

    private static func scaleFactor(for cgRect: CGRect) -> CGFloat {
        let appKit = OverlayController.appKitRect(cgRect)
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(appKit) }) ?? NSScreen.main
        return screen?.backingScaleFactor ?? 2
    }
}
