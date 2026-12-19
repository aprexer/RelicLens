import AppKit
import SwiftUI

/// A transparent, click-through window drawn on top of the game. It never sends anything
/// to Warframe; it's just a picture floating above it.
@MainActor
final class OverlayController {
    static let shared = OverlayController()

    private var panel: NSPanel?
    private var generation = 0

    static func appKitRect(_ cg: CGRect) -> NSRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? cg.maxY
        return NSRect(x: cg.minX, y: mainHeight - cg.maxY, width: cg.width, height: cg.height)
    }

    func show(matches: [RewardMatch], frame cg: CGRect, seconds: Double) {
        present(AnyView(OverlayView(matches: matches)), in: Self.appKitRect(cg), seconds: seconds)
    }

    func showMessage(_ text: String, seconds: Double) {
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let rect = NSRect(x: screen.midX - 280, y: screen.maxY - 130, width: 560, height: 70)
        present(AnyView(MessageView(text: text)), in: rect, seconds: seconds)
    }

    func hide() {
        generation += 1
        panel?.orderOut(nil)
        panel = nil
    }

    private func present(_ view: AnyView, in rect: NSRect, seconds: Double) {
        panel?.orderOut(nil)
        let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .screenSaver
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.contentView = NSHostingView(rootView: view)
        p.setFrame(rect, display: true)
        p.orderFrontRegardless()
        panel = p

        generation += 1
        let gen = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, self.generation == gen else { return }
            self.panel?.orderOut(nil)
            self.panel = nil
        }
    }
}

struct OverlayView: View {
    let matches: [RewardMatch]

    private var bestID: UUID? {
        matches.max { a, b in
            (a.item.plat ?? -1, a.item.ducats ?? 0) < (b.item.plat ?? -1, b.item.ducats ?? 0)
        }?.id
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(matches) { m in
                    RewardCard(match: m, isBest: m.id == bestID)
                        .frame(width: min(240, geo.size.width / 4.6))
                        .position(x: m.rect.midX * geo.size.width,
                                  y: min(geo.size.height - 80, m.rect.maxY * geo.size.height + 75))
                }
            }
        }
    }
}

struct RewardCard: View {
    let match: RewardMatch
    let isBest: Bool

    var body: some View {
        let it = match.item
        VStack(spacing: 3) {
            if isBest {
                Text("★ BEST PICK")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.yellow)
            }
            Text(fmtPlat(it.plat))
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            HStack(spacing: 8) {
                Text("\(it.ducats.map(String.init) ?? "–") ducats")
                Text("vol \(it.volume.map(String.init) ?? "–")")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            if it.vaulted {
                Text("VAULTED")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.orange)
            }
            Text(it.name)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.8)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(isBest ? Color.yellow : Color.white.opacity(0.25), lineWidth: isBest ? 2.5 : 1))
    }
}

struct MessageView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Capsule().fill(Color.black.opacity(0.82)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
