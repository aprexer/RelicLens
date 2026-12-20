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
final class OverlayController: ObservableObject {
    static let shared = OverlayController()

    enum Mode { case none, rewards, relics, riven, message }

    private var panel: NSPanel?
    private var host: NSHostingView<AnyView>?
    private var generation = 0
    @Published private(set) var mode: Mode = .none
    @Published private(set) var activeSummary: String = ""

    static func appKitRect(_ cg: CGRect) -> NSRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? cg.maxY
        return NSRect(x: cg.minX, y: mainHeight - cg.maxY, width: cg.width, height: cg.height)
    }

    func show(matches: [RewardMatch], mode pickMode: PickMode = .best, ducatPlatWarn: Double = 25,
              frame cg: CGRect, seconds: Double) {
        activeSummary = "\(matches.count) reward\(matches.count == 1 ? "" : "s") priced (\(pickMode.short))"
        let view = OverlayView(matches: matches, pickMode: pickMode, ducatPlatWarn: ducatPlatWarn)
        present(AnyView(view), in: Self.appKitRect(cg), seconds: seconds, mode: .rewards)
    }

    /// Relic labels + optional ranked owned-relic recommendation list (T-024).
    /// `seconds == nil` keeps them up until the live scanner removes them.
    func showRelics(grid: [RelicSpot], selected: RelicDetailInfo?, frame cg: CGRect, showDetail: Bool,
                    recommendations: [RelicRecommendationItem] = [], recommendationTitle: String = "",
                    recommendationSubtitle: String = "", seconds: Double?) {
        activeSummary = "\(grid.count) relic\(grid.count == 1 ? "" : "s") labelled"
        let view = AnyView(RelicOverlayView(spots: grid,
                                            detail: showDetail ? selected : nil,
                                            recommendations: recommendations,
                                            recommendationTitle: recommendationTitle,
                                            recommendationSubtitle: recommendationSubtitle))
        present(view, in: Self.appKitRect(cg), seconds: seconds, mode: .relics)
    }

    func showRiven(primary: RivenGradeReport, candidate: RivenGradeReport?, valuation: RivenValuation?,
                   frame cg: CGRect, seconds: Double) {
        activeSummary = candidate == nil
            ? "\(primary.weaponName) Riven (Grade \(primary.overallGrade))"
            : "\(primary.weaponName) Reroll (\(primary.overallGrade) → \(candidate!.overallGrade))"
        let view = AnyView(RivenOverlayView(primary: primary, candidate: candidate, valuation: valuation))
        present(view, in: Self.appKitRect(cg), seconds: seconds, mode: .riven)
    }

    func showMessage(_ text: String, seconds: Double) {
        let targetScreen = NSScreen.main ?? NSScreen.screens.first
        let screen = targetScreen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let topClearance = StatusHUDController.topSafeOffset(for: targetScreen)
        let toastHeight: CGFloat = 68
        // Sit below the notch/menu bar AND below the persistent top Status HUD bar so toasts never collide.
        let y = screen.maxY - topClearance - StatusHUDController.hudHeight - 12 - toastHeight
        let rect = NSRect(x: screen.midX - 310, y: y, width: 620, height: toastHeight)
        present(AnyView(MessageView(text: text)), in: rect, seconds: seconds, mode: .message)
    }

    func hide() {
        generation += 1
        panel?.orderOut(nil)
        panel = nil
        host = nil
        mode = .none
        activeSummary = ""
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
        let foundry = FoundryStore.shared
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(matches) { m in
                    let meta = inv.rewardCardMeta(for: m.item.name, using: store, isMastered: { foundry.isMastered($0) })
                    let setHint = inv.counts.isEmpty ? nil : inv.setHint(for: m.item.name, using: store)
                    RewardCard(match: m,
                               isBest: m.id == bestID,
                               ducatMode: pickMode == .ducats,
                               warnHighPlat: pickMode == .ducats && (m.item.plat ?? 0) >= ducatPlatWarn,
                               meta: meta,
                               setHint: setHint)
                        .frame(width: min(244, geo.size.width / 4.5))
                        .position(x: m.rect.midX * geo.size.width,
                                  y: min(geo.size.height - 96, m.rect.maxY * geo.size.height + 86))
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
    let meta: RewardCardMeta
    let setHint: String?

    var body: some View {
        let it = match.item
        VStack(spacing: 2.5) {
            if isBest {
                Text(ducatMode ? "★ BEST DUCATS" : "★ BEST PICK")
                    .font(.system(size: 10.5, weight: .heavy))
                    .foregroundStyle(.yellow)
            }
            if ducatMode {
                Text("\(it.ducats.map(String.init) ?? "0") ducats")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 6) {
                    Text(fmtPlat(it.plat))
                    Text("vol \(it.volume.map(String.init) ?? "–")")
                    if let sp = meta.fullSetPlat, sp > 0 {
                        Text("· Set \(Int(sp.rounded()))p").foregroundStyle(.yellow.opacity(0.9))
                    }
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            } else {
                Text(fmtPlat(it.plat))
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 6) {
                    Text("\(it.ducats.map(String.init) ?? "–") duc")
                    Text("vol \(it.volume.map(String.init) ?? "–")")
                    if let sp = meta.fullSetPlat, sp > 0 {
                        Text("· Set \(Int(sp.rounded()))p").foregroundStyle(.yellow.opacity(0.9))
                    }
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
            if warnHighPlat {
                Text("⚠︎ SELL FOR PLAT (\(fmtPlat(it.plat)))")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(.red)
            }
            // Compact metadata badges (T-025): owned/needed, vaulted, mastered, or set need
            HStack(spacing: 5) {
                if meta.isVaulted {
                    Text("VAULTED")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.orange)
                }
                if meta.isMastered {
                    Text("MASTERED")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.yellow)
                }
                if let ownText = meta.ownedNeededText {
                    let satisfied = (meta.requiredCount ?? 1) <= meta.ownedCount
                    Text("OWN \(ownText)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(satisfied ? .cyan : .white.opacity(0.78))
                }
                if let setHint, !meta.isMastered {
                    Text(setHint)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                } else if meta.needsForUnmasteredSet && meta.ownedCount == 0 {
                    Text("NEED")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.green)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            Text(it.name)
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.86)))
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
    var recommendations: [RelicRecommendationItem] = []
    var recommendationTitle: String = ""
    var recommendationSubtitle: String = ""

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
                if !recommendations.isEmpty {
                    let recWidth: CGFloat = 248
                    // Place in the bottom-right when a right-side relic detail card is open, otherwise top-right.
                    let yPos: CGFloat = detail != nil
                        ? max(220, geo.size.height - 132)
                        : min(geo.size.height - 140, 210)
                    RelicRecommendationCard(title: recommendationTitle,
                                            subtitle: recommendationSubtitle,
                                            items: recommendations)
                        .frame(width: recWidth)
                        .position(x: geo.size.width - recWidth / 2 - 14, y: yPos)
                }
            }
        }
    }
}

/// Click-through ranked list of your best owned relics in the current fissure's era (T-024).
struct RelicRecommendationCard: View {
    let title: String
    let subtitle: String
    let items: [RelicRecommendationItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10.5, weight: .heavy))
                    .foregroundStyle(.yellow)
                Spacer()
                Text("OWNED")
                    .font(.system(size: 8.5, weight: .heavy))
                    .foregroundStyle(.cyan)
            }
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Divider().overlay(Color.white.opacity(0.18))
            ForEach(items) { item in
                HStack(spacing: 5) {
                    Text("#\(item.rank)")
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(item.rank == 1 ? .green : .white.opacity(0.65))
                        .frame(width: 18, alignment: .leading)
                    Circle()
                        .fill(item.isVisibleOnScreen ? Color.green : Color.white.opacity(0.28))
                        .frame(width: 5, height: 5)
                    Text(item.relic.id)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if item.relic.vaulted {
                        Text("V")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(.orange)
                    }
                    Text("×\(item.ownedCount)")
                        .font(.system(size: 9, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.cyan)
                    Spacer(minLength: 2)
                    Text(item.metricLabel)
                        .font(.system(size: 9.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(item.rank == 1 ? .yellow : .white.opacity(0.88))
                        .lineLimit(1)
                }
            }
            Text("Green dot = visible now · dim = scroll to find")
                .font(.system(size: 8))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 1)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.88)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.yellow.opacity(0.45), lineWidth: 1))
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
        .padding(.top, 56)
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

// MARK: - Persistent Top Status HUD Bar (toggle with Control-Option-H)

/// A lightweight, click-through status bar pinned at the top-center over Warframe.
/// Shows what RelicLens is doing right now (ready, scanning, relic picker, Live Sync,
/// pending trade confirmations) plus the keybind cheat-sheet, and hides automatically
/// when you switch away from Warframe (or whenever toggled off with Control-Option-H).
@MainActor
final class StatusHUDController {
    static let shared = StatusHUDController()
    static let hudHeight: CGFloat = 52

    private var panel: NSPanel?
    private var appObserver: NSObjectProtocol?

    /// Vertical inset from the very top edge of `screen.frame` so the bar always sits
    /// cleanly below a MacBook camera notch (`safeAreaInsets.top`) and any visible menu bar.
    static func topSafeOffset(for screen: NSScreen?) -> CGFloat {
        guard let screen else { return 54 }
        let notch = screen.safeAreaInsets.top
        let menuBar = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        return max(notch, menuBar) + 14
    }

    func start() {
        if appObserver == nil {
            appObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in StatusHUDController.shared.updateVisibility() }
            }
        }
        updateVisibility()
    }

    func updateVisibility() {
        let e = Engine.shared
        let shouldShow = (e.showStatusHUD || e.liveSyncMode != .off) && Engine.isWarframeFrontmost()
        guard shouldShow else {
            panel?.orderOut(nil)
            return
        }

        let targetScreen = NSScreen.main ?? NSScreen.screens.first
        let screen = targetScreen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width: CGFloat = min(820, screen.width - 120)
        let height = Self.hudHeight
        let topOffset = Self.topSafeOffset(for: targetScreen)
        let rect = NSRect(x: screen.midX - width / 2, y: screen.maxY - topOffset - height, width: width, height: height)

        if panel == nil {
            let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = aboveFullscreenLevel
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            p.contentView = NSHostingView(rootView: StatusHUDView())
            panel = p
        }
        if panel?.frame != rect {
            panel?.setFrame(rect, display: true)
        }
        panel?.orderFrontRegardless()
    }
}

struct StatusHUDView: View {
    @ObservedObject private var engine = Engine.shared
    @ObservedObject private var overlay = OverlayController.shared
    @ObservedObject private var store = DataStore.shared
    @ObservedObject private var trades = TradeStore.shared

    private var indicator: (color: Color, headline: String, detail: String) {
        if engine.liveSyncMode == .profileAuto {
            let detail = engine.liveSyncStatus.isEmpty
                ? "Scroll Show Profile → Equipment (skips grey tiles automatically)"
                : engine.liveSyncStatus
            return (.green, "LIVE PROFILE SYNC", detail)
        }
        if engine.liveSyncMode == .inventoryParts {
            let detail = engine.liveSyncStatus.isEmpty
                ? "Scroll Inventory → Prime Parts or Void Relics"
                : engine.liveSyncStatus
            return (.green, "LIVE INVENTORY SYNC", detail)
        }
        if engine.isScanning {
            return (.cyan, "SCANNING SCREEN…", "Reading Warframe window with Vision OCR")
        }
        if !engine.hasScreenAccess {
            return (.orange, "NO SCREEN ACCESS", "Allow Screen Recording in System Settings, then reopen RelicLens")
        }
        switch overlay.mode {
        case .rewards:
            return (.yellow, "REWARD SCREEN", overlay.activeSummary)
        case .relics:
            return (.green, "RELIC PICKER", "\(overlay.activeSummary) · Mode: \(engine.pickMode.short)")
        case .riven:
            return (.purple, "RIVEN OVERLAY", overlay.activeSummary)
        case .none, .message:
            let watching = engine.watchStatus.hasPrefix("Watching")
            let headline = watching ? "RelicLens Ready" : "Waiting for Warframe Log"
            let dot: Color = watching ? .green : .orange
            let relicText = engine.liveRelics ? "Relics: Auto (\(engine.pickMode.short))" : "Relics: Manual"
            let rewardText = engine.autoScan ? "Rewards: Auto" : "Rewards: Manual"
            let priceNote = store.relics.isEmpty ? " · Loading prices…" : ""
            return (dot, headline, "\(relicText) · \(rewardText)\(priceNote)")
        }
    }

    var body: some View {
        let state = indicator
        let pendingTrades = trades.unconfirmedTrades.count + trades.pendingConfirmations.count
        let borderColor: Color = engine.liveSyncMode != .off ? .green.opacity(0.85) : state.color.opacity(0.45)

        VStack(spacing: 2) {
            HStack(spacing: 7) {
                Circle()
                    .fill(state.color)
                    .frame(width: 8, height: 8)
                Text(state.headline)
                    .font(.system(size: 11.5, weight: .heavy))
                    .foregroundStyle(.white)
                Text("·")
                    .foregroundStyle(.white.opacity(0.45))
                Text(state.detail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if pendingTrades > 0 {
                    Text("\(pendingTrades) trade\(pendingTrades == 1 ? "" : "s") to confirm")
                        .font(.system(size: 9.5, weight: .heavy))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange))
                }
            }

            HStack(spacing: 10) {
                Text("⌃⌥R Scan now")
                Text("·")
                Text("⌃⌥O Panel")
                Text("·")
                Text("⌃⌥H Hide HUD")
                if engine.liveSyncMode != .off {
                    Text("·")
                    Text("⌃⌥O → Stop Live Sync").foregroundStyle(.green.opacity(0.9))
                }
            }
            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.58))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.82)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderColor, lineWidth: engine.liveSyncMode != .off ? 1.5 : 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
