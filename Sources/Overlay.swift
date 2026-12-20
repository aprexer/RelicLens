// Click-through floating overlay: fissure reward cards (plat & ducat modes, owned/set tags),
// relic badges, relic odds + where-to-farm card, riven grade/reroll card, and toast messages.

import AppKit
import SwiftUI

/// Window level that sits above fullscreen games (which cover the display with a
/// "shielding" window), so the overlay and control panel stay visible.
let aboveFullscreenLevel = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)

/// A transparent, click-through window drawn on top of the game. It never sends anything
/// to Warframe; it's just a picture floating above it.
@MainActor
final class OverlayController {
    static let shared = OverlayController()

    enum Mode { case none, rewards, relics, riven, syncHUD, message }

    private var panel: NSPanel?
    private var host: NSHostingView<AnyView>?
    private var generation = 0
    private(set) var mode: Mode = .none

    static func appKitRect(_ cg: CGRect) -> NSRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? cg.maxY
        return NSRect(x: cg.minX, y: mainHeight - cg.maxY, width: cg.width, height: cg.height)
    }

    func show(matches: [RewardMatch], mode pickMode: PickMode = .best, ducatPlatWarn: Double = 25,
              frame cg: CGRect, seconds: Double) {
        let view = OverlayView(matches: matches, pickMode: pickMode, ducatPlatWarn: ducatPlatWarn)
        present(AnyView(view), in: Self.appKitRect(cg), seconds: seconds, mode: .rewards)
    }

    /// Relic labels. `seconds == nil` keeps them up until the live scanner removes them.
    func showRelics(grid: [RelicSpot], selected: RelicDetailInfo?, frame cg: CGRect, showDetail: Bool, seconds: Double?) {
        let view = AnyView(RelicOverlayView(spots: grid, detail: showDetail ? selected : nil))
        present(view, in: Self.appKitRect(cg), seconds: seconds, mode: .relics)
    }

    func showRiven(primary: RivenGradeReport, candidate: RivenGradeReport?, valuation: RivenValuation?,
                   frame cg: CGRect, seconds: Double) {
        let view = AnyView(RivenOverlayView(primary: primary, candidate: candidate, valuation: valuation))
        present(view, in: Self.appKitRect(cg), seconds: seconds, mode: .riven)
    }

    func showMessage(_ text: String, seconds: Double) {
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let rect = NSRect(x: screen.midX - 300, y: screen.maxY - 130, width: 600, height: 74)
        present(AnyView(MessageView(text: text)), in: rect, seconds: seconds, mode: .message)
    }

    func showSyncHUD(_ text: String) {
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let rect = NSRect(x: screen.midX - 340, y: screen.maxY - 88, width: 680, height: 54)
        present(AnyView(SyncHUDView(text: text)), in: rect, seconds: nil, mode: .syncHUD)
    }

    func hideSyncHUD() {
        if mode == .syncHUD { hide() }
    }

    func hide() {
        generation += 1
        panel?.orderOut(nil)
        panel = nil
        host = nil
        mode = .none
    }

    func hideRelics() {
        if mode == .relics { hide() }
    }

    private func present(_ view: AnyView, in rect: NSRect, seconds: Double?, mode newMode: Mode) {
        generation += 1
        let gen = generation

        if let p = panel, let h = host, p.frame == rect {
            h.rootView = view
            p.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
            let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = aboveFullscreenLevel
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            let h = NSHostingView(rootView: view)
            p.contentView = h
            p.setFrame(rect, display: true)
            p.orderFrontRegardless()
            panel = p
            host = h
        }
        mode = newMode

        guard let seconds else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, self.generation == gen else { return }
            self.hide()
        }
    }
}

// MARK: - Reward screen

struct OverlayView: View {
    let matches: [RewardMatch]
    let pickMode: PickMode
    let ducatPlatWarn: Double

    private var bestID: UUID? {
        DataStore.bestRewardID(matches: matches, mode: pickMode)
    }

    var body: some View {
        let inv = InventoryStore.shared
        let store = DataStore.shared
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(matches) { m in
                    let owned = inv.ownedCount(for: m.item.name)
                    let setHint = inv.counts.isEmpty ? nil : inv.setHint(for: m.item.name, using: store)
                    RewardCard(match: m,
                               isBest: m.id == bestID,
                               ducatMode: pickMode == .ducats,
                               warnHighPlat: pickMode == .ducats && (m.item.plat ?? 0) >= ducatPlatWarn,
                               ownedCount: owned,
                               setHint: setHint)
                        .frame(width: min(244, geo.size.width / 4.5))
                        .position(x: m.rect.midX * geo.size.width,
                                  y: min(geo.size.height - 90, m.rect.maxY * geo.size.height + 82))
                }
            }
        }
    }
}

struct RewardCard: View {
    let match: RewardMatch
    let isBest: Bool
    let ducatMode: Bool
    let warnHighPlat: Bool
    let ownedCount: Int
    let setHint: String?

    var body: some View {
        let it = match.item
        VStack(spacing: 3) {
            if isBest {
                Text(ducatMode ? "★ BEST DUCATS" : "★ BEST PICK")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.yellow)
            }
            if ducatMode {
                Text("\(it.ducats.map(String.init) ?? "0") ducats")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 8) {
                    Text(fmtPlat(it.plat))
                    Text("vol \(it.volume.map(String.init) ?? "–")")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            } else {
                Text(fmtPlat(it.plat))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 8) {
                    Text("\(it.ducats.map(String.init) ?? "–") ducats")
                    Text("vol \(it.volume.map(String.init) ?? "–")")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            }
            if warnHighPlat {
                Text("⚠︎ SELL FOR PLAT (\(fmtPlat(it.plat)))")
                    .font(.system(size: 9.5, weight: .heavy))
                    .foregroundStyle(.red)
            }
            HStack(spacing: 6) {
                if it.vaulted {
                    Text("VAULTED")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.orange)
                }
                if ownedCount > 0 {
                    Text("OWNED ×\(ownedCount)")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.cyan)
                }
                if let setHint {
                    Text(setHint)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.green)
                }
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
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.84)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(isBest ? Color.yellow : Color.white.opacity(0.25), lineWidth: isBest ? 2.5 : 1))
    }
}

// MARK: - Relic picker

func tierColor(_ t: Int) -> Color {
    switch t {
    case 0: return Color(red: 0.35, green: 0.85, blue: 0.45)
    case 1: return Color(red: 0.95, green: 0.80, blue: 0.30)
    default: return Color(red: 0.95, green: 0.40, blue: 0.35)
    }
}

func pct(_ p: Double) -> String {
    let v = p * 100
    return v.rounded() == v ? "\(Int(v))%" : String(format: "%.1f%%", v)
}

struct RelicOverlayView: View {
    let spots: [RelicSpot]
    let detail: RelicDetailInfo?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(spots) { s in
                    RelicBadge(spot: s)
                        .frame(width: 178)
                        .position(x: min(max(s.rect.midX * geo.size.width, 94), geo.size.width - 94),
                                  y: min(geo.size.height - 34, s.rect.maxY * geo.size.height + 32))
                }
                if let d = detail {
                    let cardWidth: CGFloat = 340
                    RelicDetailCard(info: d)
                        .frame(width: cardWidth)
                        .position(x: min(max(d.rect.midX * geo.size.width, cardWidth / 2 + 8), geo.size.width - cardWidth / 2 - 8),
                                  y: min(max(d.rect.maxY * geo.size.height + 165, 180), geo.size.height - 180))
                }
            }
        }
    }
}

struct RelicBadge: View {
    let spot: RelicSpot

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                if spot.isPick {
                    Text("#1 USE THIS")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 4)
                        .background(Capsule().fill(tierColor(0)))
                } else {
                    Text("#\(spot.rank)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                Text(spot.name)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(spot.vaulted ? "VAULTED" : "IN DROPS")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(spot.vaulted ? Color.orange : Color.green)
            }
            if spot.mode == .ducats {
                Text("~\(Int(spot.ducatValue.rounded())) ducats · ~\(String(format: "%.1f", spot.value))p")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.yellow)
            } else {
                Text("~\(String(format: "%.1f", spot.value)) plat to crack")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(tierColor(spot.tier))
            }
            HStack(spacing: 3) {
                Circle().fill(spot.bestRarity.color).frame(width: 5, height: 5)
                Text("\(shortName(spot.bestName)) \(fmtPlat(spot.bestPlat)) · \(pct(spot.bestChanceIntact))→\(pct(spot.bestChanceRadiant))")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.84)))
        .overlay(RoundedRectangle(cornerRadius: 7)
            .stroke(spot.isPick ? tierColor(0) : tierColor(spot.tier).opacity(0.45), lineWidth: spot.isPick ? 2.5 : 1))
    }
}

struct RelicDetailCard: View {
    let info: RelicDetailInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(info.name) Relic").font(.system(size: 14, weight: .bold))
                if let r = info.refinement { Text(r.label).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)) }
                Spacer()
                Text(info.vaulted ? "VAULTED" : "IN DROPS")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(info.vaulted ? Color.orange : Color.green)
            }
            Text(info.verdict)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tierColor(0))

            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 3) {
                GridRow {
                    Text("Item")
                    Text("Plat").gridColumnAlignment(.trailing)
                    Text("Int").gridColumnAlignment(.trailing)
                    Text("Rad").gridColumnAlignment(.trailing)
                    Text("Duc").gridColumnAlignment(.trailing)
                }
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.6))
                ForEach(info.rows) { r in
                    GridRow {
                        HStack(spacing: 4) {
                            Circle().fill(r.rarity.color).frame(width: 6, height: 6)
                            Text(shortName(r.name)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        Text(r.plat.map { String(format: $0 >= 10 ? "%.0f" : "%.1f", $0) } ?? "–")
                        Text(pct(r.chances[0]))
                        Text(pct(r.chances[3]))
                        Text(r.ducats.map(String.init) ?? "–")
                    }
                    .font(.system(size: 11))
                }
            }

            Divider().overlay(Color.white.opacity(0.2))
            HStack(spacing: 10) {
                ForEach(0..<Refinement.allCases.count, id: \.self) { i in
                    VStack(spacing: 0) {
                        Text(String(Refinement.allCases[i].label.prefix(3)))
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white.opacity(0.6))
                        Text(String(format: "%.1f", info.evs[i]))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                }
                VStack(spacing: 0) {
                    Text("RADSHARE").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.6))
                    Text(String(format: "%.1f", info.evShare)).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.yellow)
                }
                Spacer()
                if let p = info.relicPlat {
                    VStack(spacing: 0) {
                        Text("SELLS FOR").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.6))
                        Text(fmtPlat(p)).font(.system(size: 11, weight: .bold))
                    }
                }
            }
            Text("Average plat per crack · Intact ducats ~\(Int((info.ducatEvs.first ?? 0).rounded()))")
                .font(.system(size: 8.5))
                .foregroundStyle(.white.opacity(0.55))

            if !info.farmSources.isEmpty {
                Divider().overlay(Color.white.opacity(0.18))
                Text("Best places to farm")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                ForEach(info.farmSources) { src in
                    HStack(spacing: 4) {
                        Text(src.place)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if let ref = src.refinement {
                            Text("(\(ref))").foregroundStyle(.yellow)
                        }
                        Spacer()
                        Text(String(format: "%.1f%%", src.chance))
                            .monospacedDigit()
                            .foregroundStyle(.green)
                    }
                    .font(.system(size: 9.5))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.90)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.25), lineWidth: 1))
    }
}

// MARK: - Riven / Reroll Overlay (Phase 5)

struct RivenOverlayView: View {
    let primary: RivenGradeReport
    let candidate: RivenGradeReport?
    let valuation: RivenValuation?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(primary.weaponName) Riven")
                    .font(.system(size: 15, weight: .bold))
                Text(String(format: "Dispo %.2f", primary.disposition))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                if let floor = valuation?.floorBuyout {
                    Text("Unrolled ~\(floor)p")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
                if let sim = valuation?.similarMedianPlat {
                    Text("Similar ~\(sim)p")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.yellow)
                }
            }

            if let candidate {
                Text(RivenGrader.compareReroll(current: primary, candidate: candidate))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.green)
                HStack(alignment: .top, spacing: 14) {
                    RivenGradeColumn(title: "CURRENT ROLL", report: primary)
                    Divider().overlay(Color.white.opacity(0.2))
                    RivenGradeColumn(title: "NEW ROLL", report: candidate)
                }
            } else {
                RivenGradeColumn(title: "GRADE \(primary.overallGrade) (\(Int(primary.overallScore.rounded()))/100) — \(primary.summary)", report: primary)
            }
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(width: candidate == nil ? 380 : 580)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.90)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.purple.opacity(0.7), lineWidth: 2))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 46)
    }
}

private struct RivenGradeColumn: View {
    let title: String
    let report: RivenGradeReport

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 10, weight: .heavy)).foregroundStyle(.purple)
                Spacer()
                Text("\(report.overallGrade) · \(Int(report.overallScore.rounded()))")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.yellow)
            }
            ForEach(report.gradedStats) { st in
                HStack(spacing: 5) {
                    Text(st.tierLetter)
                        .font(.system(size: 10, weight: .heavy))
                        .frame(width: 14)
                        .foregroundStyle(st.isNegative ? (st.tierLetter == "S" ? .green : .red) : .yellow)
                    Text(st.rawText)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            .background(Capsule().fill(Color.black.opacity(0.84)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SyncHUDView: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Color.green).frame(width: 9, height: 9)
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(Color.black.opacity(0.88)))
        .overlay(Capsule().stroke(Color.green.opacity(0.75), lineWidth: 1.5))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
